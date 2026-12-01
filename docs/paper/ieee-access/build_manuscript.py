#!/usr/bin/env python3
"""Build the IEEE Access LaTeX/PDF from the repository's Markdown manuscript.

Use the official, unmodified template assets in template/. Main paper text,
reference numbering, captions and tables are read from ../draft.md; no numerical
results are recomputed. Generated TeX/vector figure PDFs are publication assets;
transient LaTeX outputs stay in the hardware project's ignored build directory.
"""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import zipfile
import cairosvg

HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[2]
PAPER=HERE.parent/'draft.md'
BUILD=ROOT/'RISCV/e203_tmr/e203_tmr/build/paper-ieee-access/latex'
TEMPLATE=HERE/'template'
FIG=HERE/'figures'


def escaped(value):
    chars={'\\':r'\textbackslash{}','&':r'\&','%':r'\%','$':r'\$','#':r'\#','_':r'\_',
           '{':r'\{','}':r'\}','~':r'\textasciitilde{}','^':r'\textasciicircum{}',
           '–':'--','—':'---','≤':r'\ensuremath{\leq}', '≥':r'\ensuremath{\geq}',
           '×':r'\ensuremath{\times}', '→':r'\ensuremath{\rightarrow}', '\u00a0':' '}
    return ''.join(chars.get(c,c) for c in value)


def inline(value):
    tokens=[]
    def token(tex):
        mark=f'ZZLATEXTOKEN{len(tokens)}ZZ';tokens.append(tex);return mark
    def code(m):
        text=escaped(m[1]).replace(r'\_',r'\_\allowbreak{}').replace('/',r'/\allowbreak{}')
        return token(r'\texttt{'+text+'}')
    value=re.sub(r'`([^`]+)`',code,value)
    def link(m):
        label,url=m[1],m[2]
        if url.startswith(('http://','https://')):
            # Full DOI/URL labels should remain breakable in two-column text.
            if label.startswith(('10.','http')):return token(r'\url{'+url+'}')
            return token(r'\href{'+url+'}{'+inline(label)+'}')
        return token(inline(label))
    value=re.sub(r'\[([^\]]+)\]\(([^)]+)\)',link,value)
    value=re.sub(r'\*\*([^*]+)\*\*',lambda m:token(r'\textbf{'+inline(m[1])+'}'),value)
    value=re.sub(r'\*([^*]+)\*',lambda m:token(r'\textit{'+inline(m[1])+'}'),value)
    def citation(m):
        nums=[]
        for part in m[1].replace(' ','').split(','):
            span=re.split('[–-]',part)
            nums+=list(range(int(span[0]),int(span[1])+1)) if len(span)==2 else [int(part)]
        return token(r'\cite{'+','.join('r'+str(n) for n in nums)+'}')
    value=re.sub(r'\[(\d+(?:[–,\-]\s*\d+)*)\]',citation,value)
    value=escaped(value)
    for i,tex in enumerate(tokens):value=value.replace(f'ZZLATEXTOKEN{i}ZZ',tex)
    return value


def main():
    FIG.mkdir(exist_ok=True);BUILD.mkdir(parents=True,exist_ok=True)
    # HMR/TMR: HTML comments (generator markers) must not reach the typeset text.
    source=re.sub(r'<!--.*?-->\n?','',PAPER.read_text(),flags=re.S)
    title=source.splitlines()[0].removeprefix('# ')
    abstract=source.split('## ABSTRACT\n\n',1)[1].split('\n\n',1)[0]
    terms=re.search(r'^\*\*INDEX TERMS—\*\* (.+)$',source,re.M)[1]
    body=source.split('## I. INTRODUCTION',1)[1]
    body='## I. INTRODUCTION'+body
    body,back=body.split('## REFERENCES',1)
    bibliography,bio=back.split('## AUTHOR BIOGRAPHIES',1)
    references=[(int(m[1]),m[2]) for m in re.finditer(r'^\[(\d+)\] (.*)$',bibliography,re.M)]
    output=[];images=[];table_caption=None;list_kind=None;figure_sources={}
    def close_list():
        nonlocal list_kind
        if list_kind:output.append(r'\end{'+list_kind+'}');list_kind=None
    lines=body.splitlines();i=0;table_no=0;figure_no=0
    while i<len(lines):
        line=lines[i].strip()
        if not line:
            close_list();output.append('');i+=1;continue
        if line=='<div class="math">':
            close_list();formula=[];i+=1
            while i<len(lines) and lines[i].strip()!='</div>':
                formula.append(lines[i].strip());i+=1
            if i==len(lines) or formula[0]!=r'\[' or formula[-1]!=r'\]':
                raise ValueError('Malformed display equation')
            output += [r'\begin{equation}']+formula[1:-1]+[r'\end{equation}']
            i+=1;continue
        if line.startswith('## '):
            close_list();heading=line[3:]
            if heading.startswith('VII. '):output.append(r'\FloatBarrier')
            if heading=='ACKNOWLEDGMENT':output.append(r'\section*{Acknowledgment}')
            else:output.append(r'\section{'+escaped(re.sub(r'^[IVX]+\. ','',heading))+'}')
            i+=1;continue
        if line.startswith('### '):
            close_list();output.append(r'\subsection{'+escaped(re.sub(r'^[A-Z]\. ','',line[4:]))+'}')
            i+=1;continue
        if line.startswith('**TABLE '):
            table_caption=re.sub(r'^\*\*TABLE [IVX]+\. |\*\*$', '',line);i+=1;continue
        if line.startswith('|'):
            close_list();rows=[]
            while i<len(lines) and lines[i].strip().startswith('|'):
                row=[cell.strip() for cell in lines[i].strip().strip('|').split('|')]
                if not all(re.fullmatch(r':?-+:?',cell) for cell in row):rows.append(row)
                i+=1
            cols=len(rows[0]);table_no+=1
            numeric={1:{2,3,4,5},2:{1,2,3},3:{1,2},4:{1,2},5:{2,3},6:{1,2,3,4},7:{1,2,3,4}}.get(table_no,set())
            spec='@{}'+''.join('Z' if c in numeric else 'Y' for c in range(cols))+'@{}'
            output += [r'\begin{table*}[t]',r'\caption{'+inline(table_caption or '')+'}',
                       r'\label{tab:'+str(table_no)+'}',r'\centering\footnotesize',
                       r'\setlength{\tabcolsep}{4pt}\renewcommand{\arraystretch}{1.15}',
                       r'\begin{tabularx}{\textwidth}{'+spec+'}',r'\toprule',
                       ' & '.join(r'\textbf{'+inline(c)+'}' for c in rows[0])+r' \\',r'\midrule']
            for row in rows[1:]:output.append(' & '.join(inline(c) for c in row)+r' \\')
            output += [r'\bottomrule',r'\end{tabularx}',r'\end{table*}'];table_caption=None;continue
        image_match=re.match(r'!\[[^\]]*\]\(([^)]+)\)',line)
        if image_match:
            origin=(PAPER.parent/image_match[1]).resolve();target=FIG/(origin.stem+'.pdf')
            cairosvg.svg2pdf(url=str(origin),write_to=str(target))
            figure_sources[str(target.relative_to(HERE))]=dict(source=str(origin.relative_to(ROOT)),
                source_sha256=hashlib.sha256(origin.read_bytes()).hexdigest())
            images.append(target.name);i+=1;continue
        if line.startswith('*FIGURE '):
            close_list();figure_no+=1
            caption=re.sub(r'^\*FIGURE \d+\. |\*$', '',line)
            output += [r'\begin{figure*}[t]',r'\centering']
            limit='6.8in' if len(images)==1 else '2.65in'
            for name in images:
                output.append(r'\includegraphics[width=\textwidth,height='+limit+r',keepaspectratio]{figures/'+name+'}'+r'\par\smallskip')
            output += [r'\caption{'+inline(caption)+'}',r'\label{fig:'+str(figure_no)+'}',r'\end{figure*}']
            images=[];i+=1;continue
        ordered=re.match(r'^\d+\. (.*)$',line);bullet=re.match(r'^- (.*)$',line)
        if ordered or bullet:
            desired='enumerate' if ordered else 'itemize'
            if list_kind!=desired:
                close_list();list_kind=desired;output.append(r'\begin{'+desired+'}')
            output.append(r'\item '+inline((ordered or bullet)[1]));i+=1;continue
        close_list()
        if line.startswith('Small satellites,'):
            output.append(r'\PARstart{S}{mall} '+inline(line[len('Small '):]))
        else:output.append(inline(line))
        i+=1
    close_list()
    assert not images
    authors=HERE/'author-info.tex'
    if not authors.exists():authors.write_text(r'''% Replace these explicit placeholders with the final author list and affiliations.
\author{\uppercase{Author names to be supplied}}
\address[1]{Affiliation, city, and country to be supplied.}
\corresp{Corresponding author: name and email to be supplied.}
''')
    preamble=r'''% Generated from docs/paper/draft.md. Edit the Markdown, then rebuild.
\documentclass[nolineno]{ieeeaccess}
\usepackage[T1]{fontenc}
\usepackage[utf8]{inputenc}
\usepackage{cite,amsmath,amssymb,graphicx,booktabs,tabularx,array,url,placeins}
\usepackage[hidelinks]{hyperref}
\hypersetup{pdftitle={'''+escaped(title)+r'''},pdfsubject={Unpublished IEEE Access manuscript draft},pdfkeywords={PolarFire SoC, RISC-V, Linux, TMR, programmable recovery, fail-safe control}}
\makeatletter
\input{t1pcr.fd}
\makeatother
\DeclareFontShape{T1}{pcr}{n}{n}{<->ssub*pcr/m/n}{}
\newcolumntype{Y}{>{\raggedright\arraybackslash}X}
\newcolumntype{Z}{>{\centering\arraybackslash}X}
\renewcommand{\thetable}{\Roman{table}}
\setlength{\emergencystretch}{2em}
\setcounter{totalnumber}{4}
\renewcommand{\topfraction}{0.95}
\renewcommand{\textfraction}{0.05}
\renewcommand{\floatpagefraction}{0.75}
\begin{document}
\history{Unpublished manuscript draft. Author information pending.}
\doi{Not assigned (draft)}
\vol{DRAFT}\year{2026}
\title{'''+escaped(title)+r'''}
\input{author-info.tex}
\markboth{PolarFire SoC With a TMR Safety Domain}{PolarFire SoC With a TMR Safety Domain}
\begin{abstract}
'''+inline(abstract)+r'''
\end{abstract}
\begin{keywords}
'''+inline(terms)+r'''
\end{keywords}
\titlepgskip=-21pt
\maketitle
'''
    suffix=[r'\begin{thebibliography}{99}']
    for n,text in references:suffix.append(r'\bibitem{r'+str(n)+'} '+inline(text))
    suffix += [r'\end{thebibliography}',r'\begin{IEEEbiographynophoto}{Author information pending}',
               'Author names and short biographies are to be supplied by the authors.',r'\end{IEEEbiographynophoto}',r'\EOD',r'\end{document}']
    tex=HERE/'manuscript.tex';tex.write_text(preamble+'\n'.join(output+suffix)+'\n')
    env=dict(os.environ)
    for key in ['TEXINPUTS','TFMFONTS','T1FONTS','TEXFONTMAPS']:
        env[key]=str(TEMPLATE)+'//:'+str(HERE)+'//:'+env.get(key,'')
    command=['pdflatex','-interaction=nonstopmode','-halt-on-error','-file-line-error',
             '-output-directory='+str(BUILD),str(tex)]
    for run in range(3):
        with (BUILD/f'pdflatex-{run+1}.stdout').open('w') as log:
            result=subprocess.run(command,cwd=HERE,env=env,stdout=log,stderr=subprocess.STDOUT)
        if result.returncode:raise SystemExit('LaTeX failed; see '+str(BUILD/f'pdflatex-{run+1}.stdout'))
    shutil.copy2(BUILD/'manuscript.pdf',HERE/'manuscript.pdf')
    manifest=dict(manuscript_title=title,
                  contribution_focus='TMR safety-domain architecture and application-ready PolarFire SoC integration',
                  fpga_platform='PolarFire SoC MPFS095T-1FCSG325E',
                  fpga_evidence_scope='Libero/Synplify synthesis and structural audits; post-layout resources, timing and estimated power only for the standalone single-core/TMR pair; complete-system place-and-route/timing unverified',
                  application_readiness_scope='Reusable RTL/firmware interfaces and reference applications; board deployment remains unverified',
                  markdown_sha256=hashlib.sha256(PAPER.read_bytes()).hexdigest(),
                  tex_sha256=hashlib.sha256(tex.read_bytes()).hexdigest(),
                  pdf_sha256=hashlib.sha256((HERE/'manuscript.pdf').read_bytes()).hexdigest(),
                  official_template='ACCESS_latex_template_20260513-1-1.zip',
                  cairosvg=cairosvg.__version__,figures=figure_sources,
                  tables=table_no,figure_groups=figure_no,references=len(references),
                  abstract_words=len(abstract.split()),author_metadata='explicit placeholders; see author-info.tex',
                  numerical_results='Frozen architectural snapshots preserved; separate paired Monte Carlo and F-8 IPC checks; PolarFire F-6/F-7 synthesis plus standalone F-8 IPC block; SmartPower estimate of the standalone pair',
                  supplemental_evidence_sha256={str(f.relative_to(ROOT)):hashlib.sha256(f.read_bytes()).hexdigest()
                    for f in [ROOT/'docs/data/mss-lab/linux-campaign-validation.json',
                              ROOT/'docs/data/mss-lab/linux-mss-system-synthesis.json',
                              ROOT/'docs/data/extended-fi/validation.json',
                              ROOT/'docs/data/monte-carlo-pareto/validation.json',
                              ROOT/'docs/data/monte-carlo-pareto/results.json',
                              ROOT/'docs/data/linux-tmr-ipc/validation.json',
                              ROOT/'docs/data/power/smartpower.json']})
    archive=HERE/'ieee-access-source.zip'
    with zipfile.ZipFile(archive,'w',compression=zipfile.ZIP_DEFLATED) as package:
        package.write(tex,'manuscript.tex');package.write(authors,'author-info.tex')
        for name in figure_sources:package.write(HERE/name,name)
        for asset in sorted(TEMPLATE.iterdir()):
            if asset.is_file() and asset.suffix.lower()!='.md':package.write(asset,asset.name)
        package.write(TEMPLATE/'SOURCE.md','TEMPLATE-SOURCE.md')
        package.writestr('README.txt','IEEE Access manuscript source\nUnpublished draft; author metadata pending.\n\nEdit author-info.tex and run pdflatex manuscript.tex three times.\nThe bibliography is embedded; vector PDF figures and official template assets are included.\nNo Python, CairoSVG or BibTeX is needed for this standalone source package.\nPublication DOI/volume/date are not assigned.\n')
    manifest['source_archive_sha256']=hashlib.sha256(archive.read_bytes()).hexdigest()
    manifest['source_archive_bytes']=archive.stat().st_size
    (HERE/'build-manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
    print('Built:',HERE/'manuscript.pdf')
    print('Abstract:',len(abstract.split()),'words; tables:',table_no,'figures:',figure_no,'references:',len(references))


if __name__=='__main__':main()

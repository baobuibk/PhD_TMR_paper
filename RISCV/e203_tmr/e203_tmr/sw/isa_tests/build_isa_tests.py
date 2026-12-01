#!/usr/bin/env python3
"""Build the ISA cases in sim/cases.txt using pinned sources and the E203 env."""
import argparse
import fnmatch
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess


ROOT = Path(__file__).resolve().parents[2]
RVT = ROOT / 'sw/riscv-tests'
ARCH = ROOT / 'sw/riscv-arch-test'


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--only', default='*', help='image name glob')
    parser.add_argument('--group', choices=['isa', 'cpu', 'arch', 'all'], default='isa')
    parser.add_argument('--prefix', default=os.environ.get('RISCV_PREFIX', 'riscv64-unknown-elf-'))
    parser.add_argument('--keep-going', action='store_true', help='report all build failures, still exit nonzero')
    parser.add_argument('--march', default='rv32imc_zicsr_zifencei')
    parser.add_argument('--out', type=Path, default=ROOT/'build/isa')
    args = parser.parse_args()
    names = list(dict.fromkeys(line.split('|')[2] for line in
                 (ROOT / 'sim/cases.txt').read_text().splitlines()
                 if line and line.split('|')[0] in
                 (['isa', 'cpu', 'arch'] if args.group == 'all' else [args.group])))
    names = [name for name in names if fnmatch.fnmatchcase(name, args.only)]
    if 'a' not in args.march.split('_')[0]:
        names = [name for name in names if not name.startswith('rv32ua-p-')]
    if not names:
        parser.error('no ISA images selected')
    tools = {}
    for tool in ('gcc', 'objdump', 'objcopy', 'nm'):
        path = shutil.which(args.prefix + tool)
        if not path:
            parser.error(f'missing tool: {args.prefix + tool}; set RISCV_PREFIX or --prefix')
        tools[tool] = str(Path(path).absolute())
    provenance = json.loads((RVT / 'isa-source-manifest.json').read_text())
    for name, expected in provenance['files'].items():
        if digest(RVT / name) != expected:
            parser.error(f'upstream source changed: {name}; update provenance explicitly')
    arch_provenance = json.loads((ARCH / 'source-manifest.json').read_text())
    arch_tests = {t['name']: t for t in arch_provenance['tests']}
    if any(name in arch_tests for name in names):
        for name, expected in arch_provenance['files'].items():
            if digest(ARCH / name) != expected:
                parser.error(f'architectural source/reference changed: {name}')
    out = args.out.resolve()
    images = out / 'images'
    images.mkdir(parents=True, exist_ok=True)
    report = {
        'upstream_commit': provenance['commit'],
        'arch_test_commit': arch_provenance['commit'],
        'group': args.group,
        'gcc': subprocess.check_output([tools['gcc'], '--version'], text=True).splitlines()[0],
        'tools': tools, 'march': args.march,
        'arch_adapter_sha256': {str(p.relative_to(ROOT)): digest(p) for p in
                                sorted((ROOT / 'sw/arch_tests').glob('*')) if p.is_file()},
        'environment_sha256': {str(p.relative_to(RVT)): digest(p) for p in
                               [RVT / 'env/p/riscv_test.h', RVT / 'env/p/link.ld',
                                RVT / 'isa/macros/scalar/test_macros.h']},
        'tests': [], 'failures': [],
    }
    # E203's header still names mtval by its legacy name mbadaddr.
    # The preprocessor alias keeps the shared FI environment unchanged.
    flags = [f'-march={args.march}', '-mabi=ilp32', '-static', '-mcmodel=medany',
             '-fvisibility=hidden', '-nostdlib', '-nostartfiles', '-mno-relax',
             '-Wl,--build-id=none',
             '-Dmbadaddr=0x343', '-I' + str(RVT / 'env/p'),
             '-I' + str(RVT / 'isa/macros/scalar'), '-T' + str(RVT / 'env/p/link.ld')]
    for name in names:
        try:
            extra_sources = []
            build_flags = flags.copy()
            reference_words = None
            if name in arch_tests:
                test = arch_tests[name]
                src = ARCH / test['source']
                reference_words = (ARCH / test['reference']).read_text().split()
                if not reference_words or any(not re.fullmatch('[0-9a-fA-F]{8}', w) for w in reference_words):
                    raise RuntimeError(f'{name}: invalid upstream reference')
                expected = out / (name + '.expected.S')
                expected.write_text('.section .rodata.expected,"a",@progbits\n.balign 4\n'
                                    '.global expected_signature, expected_signature_end\nexpected_signature:\n' +
                                    ''.join('.word 0x' + w + '\n' for w in reference_words) +
                                    'expected_signature_end:\n')
                # Non-C suites assume four-byte instructions (trap skip/self-modifying code).
                arch_march = args.march if '/C/' in test['source'] else '_'.join([args.march.split('_')[0].replace('c','')]+args.march.split('_')[1:])
                build_flags = [f'-march={arch_march}', '-mabi=ilp32', '-nostdlib', '-nostartfiles',
                               '-mno-relax', '-Wl,--build-id=none', '-DXLEN=32',
                               '-I' + str(ROOT / 'sw/arch_tests'),
                               '-I' + str(ARCH / 'riscv-test-suite/env'),
                               '-T' + str(ROOT / 'sw/arch_tests/link.ld')]
                if test['trap_routine']:
                    build_flags.append('-Drvtest_mtrap_routine')
                extra_sources = [str(ROOT / 'sw/arch_tests/signature_check.S'), str(expected)]
            elif name.startswith('cpu-'):
                src = ROOT / 'sw/cpu_tests' / (name.removeprefix('cpu-') + '.S')
            else:
                match = re.fullmatch(r'(rv32u[imac])-p-(.+)', name)
                if not match:
                    parser.error(f'unsupported ISA image naming: {name}')
                src = RVT / 'isa' / match[1] / (match[2] + '.S')
            elf = out / (name + '.elf')
            dump = images / (name + '.dump')
            image = images / (name + '.riscv.verilog')
            tohost = images / (name + '.tohost')
            command = [tools['gcc'], *build_flags, str(src), *extra_sources, '-o', str(elf)]
            print(f'BUILD {name}', flush=True)
            with (out / (name + '.build.log')).open('w') as log:
                log.write(shlex.join(command) + '\n')
                log.flush()
                subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, check=True)
            symbols = subprocess.check_output([tools['nm'], '--defined-only', str(elf)], text=True)
            starts = re.findall(r'^([0-9a-fA-F]+)\s+\S\s+_start$', symbols, re.M)
            if len(starts) != 1 or int(starts[0], 16) != 0x80000000:
                raise RuntimeError(f'{name}: _start must match hardware boot address 0x80000000')
            if reference_words is not None:
                symbol_map = {m[2]: int(m[0], 16) for m in re.findall(r'^([0-9a-fA-F]+)\s+(\S)\s+(\S+)$', symbols, re.M)}
                size = symbol_map['end_signature'] - symbol_map['begin_signature']
                if size != 4 * len(reference_words):
                    raise RuntimeError(f'{name}: signature size {size} != reference size {4 * len(reference_words)}')
                (images / (name + '.signature')).write_text(
                    f'{symbol_map["begin_signature"]:08x} {symbol_map["end_signature"]:08x}\n')
                (images / (name + '.reference')).write_text('\n'.join(reference_words) + '\n')
            with dump.open('w') as stream:
                subprocess.run([tools['objdump'], '--disassemble-all', str(elf)], stdout=stream, check=True)
            # ELF addresses remain intact. Only the exported byte image is rebased.
            subprocess.run([tools['objcopy'], '-O', 'verilog', '--change-addresses=-0x80000000',
                            str(elf), str(image)], check=True)
            matches = re.findall(r'^([0-9a-fA-F]+)\s+\S\s+write_tohost$', symbols, re.M)
            if len(matches) != 1:
                raise RuntimeError(f'{name}: expected one write_tohost symbol')
            tohost.write_text(f'{int(matches[0], 16):08x}\n')
            # Match ITCM capacity to the checked-in E203 configuration.
            config = (ROOT / 'rtl/core/config.v').read_text()
            width = re.search(r'^\s*`define\s+E203_CFG_ITCM_ADDR_WIDTH\s+(\d+)', config, re.M)
            if not width:
                raise RuntimeError('cannot determine ITCM address width from config.v')
            limit = 1 << int(width[1])
            offset = None
            count = 0
            for token in image.read_text().split():
                if token.startswith('@'):
                    offset = int(token[1:], 16)
                else:
                    if offset is None or not 0 <= offset < limit or not re.fullmatch('[0-9a-fA-F]{2}', token):
                        raise RuntimeError(f'{name}: invalid image byte/offset {token} at {offset}')
                    offset += 1
                    count += 1
            report['tests'].append({'image': name, 'source': str(src.relative_to(ROOT)),
                                    'source_sha256': digest(src),
                                    'reference_words': len(reference_words) if reference_words else None,
                                    'command': command, 'tohost_pc': tohost.read_text().strip(),
                                    'bytes': count, 'image_sha256': digest(image), 'elf_sha256': digest(elf)})
        except (RuntimeError, subprocess.CalledProcessError) as error:
            report['failures'].append({'image': name, 'error': str(error)})
            print(f'BUILD FAILED {name}; see build log', flush=True)
            if not args.keep_going:
                raise
    (out / 'build-manifest.json').write_text(json.dumps(report, indent=2) + '\n')
    (out / f'build-manifest-{args.group}.json').write_text(json.dumps(report, indent=2) + '\n')
    print(f'Built {len(report["tests"])} / {len(names)} images in {images}')
    print(f'Build provenance: {out / "build-manifest.json"}')
    if report['failures']:
        raise SystemExit(1)


if __name__ == '__main__':
    main()

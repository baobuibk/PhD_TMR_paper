"""Shared source inventory and tool environment for the PolarFire port."""
import hashlib
import os
from pathlib import Path

PORT = Path(__file__).resolve().parents[1]
SOURCE = PORT.parent / 'e203_tmr/e203_tmr'

def tool_home():
    return Path(os.environ.get('LIBERO_HOME', '/home/buildmachine/Microchip/Libero_SoC_2026.1/Libero_SoC'))

def environment():
    env = dict(os.environ)
    for key in ('LM_LICENSE_FILE', 'SNPSLMD_LICENSE_FILE', 'SYNPLCTYD_LICENSE_FILE', 'SALT_LICENSE_SERVER'):
        env.setdefault(key, '1702@localhost')
    # Scope this compatibility workaround to tool subprocesses, never the login shell.
    runtime = tool_home()/'Synplify_Pro/linux_a_64/lib/libstdc++.so.6'
    if runtime.exists():
        env['LD_PRELOAD'] = str(runtime)
    env.setdefault('QT_QPA_PLATFORM', 'offscreen')
    return env

def inventory(name='rtl.f'):
    incs, files = [], []
    for line in (SOURCE/'filelist'/name).read_text().splitlines():
        line = line.strip()
        if not line or line.startswith('#'): continue
        if line.startswith('+incdir+'):
            incs.append(SOURCE/line[8:])
        else:
            files.append(SOURCE/line)
    return incs, files

def hashes(paths):
    return {str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(set(paths))}

def tcl(value):
    value = str(value)
    if any(c in value for c in '{}\n\r'): raise ValueError('Unsupported Tcl path: '+value)
    return '{'+value+'}'


def qualify_includes(stage):
    """Give Libero HDL-core parsing the same header files as Synplify.

    HDL-core extraction does not consume Synplify's include_path option.
    Unique staged basenames are qualified; unknown includes remain untouched.
    """
    import re
    paths=[p for p in stage.rglob('*') if p.is_file()]
    lookup={p.name:p for p in paths}
    if len(lookup)!=len(paths):
        raise ValueError('Duplicate staged basename: cannot qualify includes unambiguously')
    for path in paths:
        original=path.read_text()
        updated=re.sub(r'`include\s+"([^"\n]+)"',
                       lambda m:'`include "'+str(lookup[m[1]])+'"' if m[1] in lookup else m[0],original)
        if updated!=original:path.write_text(updated)

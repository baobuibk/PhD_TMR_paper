#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
prefix="${RISCV_PREFIX:-riscv64-unknown-elf-}"
mkdir -p build/lab-firmware
"${prefix}gcc" -march=rv32imc -mabi=ilp32 -nostdlib -nostartfiles -Wl,-Ttext=0x80000000 -Wl,--build-id=none sw/lab_smoke.S -o build/lab-firmware/smoke.elf
"${prefix}objcopy" -O binary build/lab-firmware/smoke.elf build/lab-firmware/smoke.bin
python3 - <<'PY'
from pathlib import Path
b=Path('build/lab-firmware/smoke.bin').read_bytes();b+=bytes((-len(b))%4)
Path('tb/lab_smoke.hex').write_text(''.join(f'{int.from_bytes(b[i:i+4],"little"):08x}\n' for i in range(0,len(b),4)))
PY

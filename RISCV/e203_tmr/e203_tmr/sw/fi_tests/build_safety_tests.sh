#!/usr/bin/env bash
# HMR/TMR F-2: preserve ELF/build products in build/; publish only image fixtures.
set -euo pipefail
project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$project_dir"
compiler_prefix="${RISCV_PREFIX:-riscv64-unknown-elf-}"
image_dir="${SAFETY_IMAGE_DIR:-sw/images}"
mkdir -p build/safety/images "$image_dir"
for variant in control noack badack aon; do
  defines=()
  if [[ "$variant" == noack ]]; then defines+=(-DSAFETY_NO_ACK); fi
  if [[ "$variant" == badack ]]; then defines+=(-DSAFETY_BAD_ACK); fi
  if [[ "$variant" == aon ]]; then defines+=(-DSAFETY_AON_BUSY); fi
  output="build/safety/images/safety-$variant"
  "${compiler_prefix}gcc" -march="${RISCV_MARCH:-rv32imac_zicsr_zifencei}" -mabi=ilp32 \
    -nostdlib -nostartfiles -mno-relax -Wl,--build-id=none -Dmbadaddr=0x343 \
    -I sw/riscv-tests/env/p -I sw/riscv-tests/isa/macros/scalar \
    -T sw/riscv-tests/env/p/link.ld "${defines[@]}" sw/fi_tests/safety_control.S -o "$output.elf"
  "${compiler_prefix}objdump" -d "$output.elf" > "$output.dump"
  "${compiler_prefix}objcopy" -O verilog --change-addresses=-0x80000000 \
    "$output.elf" "$image_dir/safety-$variant.riscv.verilog"
done

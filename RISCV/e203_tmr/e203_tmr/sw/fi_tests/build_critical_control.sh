#!/usr/bin/env bash
# F-2 follow-up fixtures. ELF/disassembly stay under build/.
set -euo pipefail
project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$project_dir"
compiler_prefix="${RISCV_PREFIX:-riscv64-unknown-elf-}"
image_dir="${CRITICAL_IMAGE_DIR:-$project_dir/sw/images}"
mkdir -p "$image_dir" build/f2-followup/images
for variant in control latent immediate; do
  defines=()
  if [[ "$variant" == latent ]]; then defines+=(-DCONTROL_LATENT); fi
  if [[ "$variant" == immediate ]]; then defines+=(-DRCV_IMMEDIATE); fi
  output="build/f2-followup/images/critical-$variant"
  "${compiler_prefix}gcc" -march="${RISCV_MARCH:-rv32imac_zicsr_zifencei}" -mabi=ilp32 \
    -nostdlib -nostartfiles -mno-relax -Wl,--build-id=none \
    -T sw/riscv-tests/env/p/link.ld "${defines[@]}" sw/fi_tests/critical_control.S -o "$output.elf"
  "${compiler_prefix}objdump" -d "$output.elf" > "$output.dump"
  "${compiler_prefix}objcopy" -O verilog --change-addresses=-0x80000000 \
    "$output.elf" "$image_dir/critical-$variant.riscv.verilog"
done

#!/usr/bin/env bash
# =============================================================================
# build_spi_loader.sh -- build the loader of the SPI load case
#
# Source : spi_loader.S (this directory), linked at the flash base 0x2000_0000.
# Output : <GEN_DIR>/spi-loader           ELF
#          <GEN_DIR>/spi-loader.dump      disassembly
#          <GEN_DIR>/spi-loader.verilog   byte image, addresses from 0 (flash
#                                         offset), read by tb_top.v through
#                                         +SPI_LOADER=<file>
# GEN_DIR defaults to sw/images; override with FI_IMAGE_DIR for an isolated build.
#
# Usage: ./build_spi_loader.sh [SPI_SCKDIV]     (default 2: SPI clock = clk/6)
# Toolchain: same as 02_tb/sw/fi_tests/build_fi_tests.sh; override with
# RISCV_PREFIX=<path/prefix->.
# =============================================================================
set -euo pipefail

winpwd() { pwd -W 2>/dev/null || pwd; }
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && winpwd)"
HB_DIR="$(cd "${SCRIPT_DIR}/../.." && winpwd)"
GEN_DIR="${FI_IMAGE_DIR:-${HB_DIR}/sw/images}"
TC_BIN="${HB_DIR}/02_tb/sw/toolchain/riscv64-unknown-elf-toolchain-10.2.0-2020.12.8-x86_64-w64-mingw32/riscv64-unknown-elf-toolchain-10.2.0-2020.12.8-x86_64-w64-mingw32/bin"
RISCV_PREFIX="${RISCV_PREFIX:-riscv64-unknown-elf-}"

GCC="${RISCV_PREFIX}gcc"
OBJDUMP="${RISCV_PREFIX}objdump"
OBJCOPY="${RISCV_PREFIX}objcopy"
command -v "${GCC}" >/dev/null 2>&1 || [ -x "${GCC}.exe" ] || { echo "toolchain not found: ${GCC} (on Linux set RISCV_PREFIX, e.g. riscv64-unknown-elf-)" >&2; exit 1; }

SCKDIV="${1:-2}"
out="${GEN_DIR}/spi-loader"
mkdir -p "${GEN_DIR}"

echo "==> spi-loader (SPI_SCKDIV=${SCKDIV})"
"${GCC}" -march=rv32i_zicsr_zifencei -mabi=ilp32 -static -mcmodel=medany \
  -nostdlib -nostartfiles -mno-relax \
  -Wl,-Ttext=0x20000000 -Wl,-e,_start -Wl,--build-id=none \
  -DSPI_SCKDIV="${SCKDIV}" \
  "${SCRIPT_DIR}/spi_loader.S" -o "${out}"
"${OBJDUMP}" --disassemble "${out}" > "${out}.dump"
"${OBJCOPY}" -O verilog -j .text "${out}" "${out}.verilog"
sed -i 's/@200/@000/g' "${out}.verilog"

size="$(sed -n 's/^\([0-9a-f]\{8\}\) <stage2_end>:.*/\1/p' "${out}.dump")"
echo "    -> ${out}.verilog"
grep -n '^@' "${out}.verilog" | sed 's/^/    section /'
[ -n "${size}" ] && echo "    end of the loader: 0x${size}"
exit 0

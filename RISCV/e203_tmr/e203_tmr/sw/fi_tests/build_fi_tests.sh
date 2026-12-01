#!/usr/bin/env bash
# =============================================================================
# build_fi_tests.sh -- build the fault-injection firmware (fi_sum.S, fi_irq.S,
# fi_irq_c.c) into
# the memory images tb_top.v loads (<GEN_DIR>/<name>.riscv.verilog).
#
# Variants (all from fi_sum.S):
#   fi-p-sum    base: enable HMR, compute, check result
#   fi-p-cnt    -DFI_CHECK_CNT : also requires recovery/error counters >= 1
#   fi-p-mask2  -DFI_MASK=0x4  : core 2 masked, requires counters == 0
#
# Toolchain: the Windows (mingw) SiFive GCC 10.2 bundled under
# 02_tb/sw/toolchain/ (runs natively from Git Bash; no WSL needed).
# Override with RISCV_PREFIX=<path/prefix->.
#
# HMR/TMR: GCC 13-compatible ISA flags; disable build-id to preserve the boot
# entry and rebase exported bytes by -0x80000000 without changing ELF addresses.
# Set FI_IMAGE_DIR to keep generated images outside sw/images/.
#
# The TB detects the end of a test when the core commits the instruction at
# write_tohost (riscv-tests env). The prebuilt ISA images have it at
# 0x80000086 (tb_top.v default PC_WRITE_TOHOST), but GCC 10.2/binutils 2.35
# compresses a few env instructions the original toolchain did not, so here
# it lands elsewhere. This script reads the real address from the .dump and
# writes it to <name>.tohost; run_fi_suite.sh passes it as +TOHOST_PC=<hex>.
#
# Usage: ./build_fi_tests.sh            (from any directory)
# =============================================================================
set -euo pipefail

# pwd -W (Windows-style path, needed by the native mingw toolchain) exists
# only in Git Bash/MSYS; fall back to plain pwd on Linux/WSL.
winpwd() { pwd -W 2>/dev/null || pwd; }
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && winpwd)"
HB_DIR="$(cd "${SCRIPT_DIR}/../.." && winpwd)"
RVT_DIR="${HB_DIR}/sw/riscv-tests"
GEN_DIR="${FI_IMAGE_DIR:-${HB_DIR}/sw/images}"
TC_BIN="${HB_DIR}/02_tb/sw/toolchain/riscv64-unknown-elf-toolchain-10.2.0-2020.12.8-x86_64-w64-mingw32/riscv64-unknown-elf-toolchain-10.2.0-2020.12.8-x86_64-w64-mingw32/bin"
RISCV_PREFIX="${RISCV_PREFIX:-riscv64-unknown-elf-}"

GCC="${RISCV_PREFIX}gcc"
OBJDUMP="${RISCV_PREFIX}objdump"
OBJCOPY="${RISCV_PREFIX}objcopy"
command -v "${GCC}" >/dev/null 2>&1 || [ -x "${GCC}.exe" ] || { echo "toolchain not found: ${GCC} (on Linux set RISCV_PREFIX, e.g. riscv64-unknown-elf-)" >&2; exit 1; }

SRC="${SCRIPT_DIR}/fi_sum.S"
mkdir -p "${GEN_DIR}"

build_one() {
  local name="$1"; shift
  local out="${GEN_DIR}/${name}"
  echo "==> ${name}  (defines: $*)"
  "${GCC}" -march="${RISCV_MARCH:-rv32imac_zicsr_zifencei}" -mabi=ilp32 -static -mcmodel=medany \
    -fvisibility=hidden -nostdlib -nostartfiles -mno-relax \
    -Wl,--build-id=none -Dmbadaddr=0x343 \
    -I"${RVT_DIR}/env/p" -I"${RVT_DIR}/isa/macros/scalar" \
    -T"${RVT_DIR}/env/p/link.ld" "$@" ${C_FLAGS:-} \
    ${CRT_SRC:+"${CRT_SRC}"} "${SRC}" -o "${out}"
  "${OBJDUMP}" --disassemble-all "${out}" > "${out}.dump"
  # HMR/TMR: keep ELF CPU addresses; rebase only the exported byte image.
  "${OBJCOPY}" -O verilog --change-addresses=-0x80000000 "${out}" "${out}.verilog"
  cp -f "${out}.verilog" "${out}.riscv.verilog"
  local tohost
  tohost="$(sed -n 's/^\([0-9a-f]\{8\}\) <write_tohost>:.*/\1/p' "${out}.dump")"
  [ -n "${tohost}" ] || { echo "ERROR: no write_tohost symbol in ${out}.dump" >&2; exit 1; }
  echo "${tohost}" > "${out}.tohost"
  echo "    write_tohost = 0x${tohost} (run with +TOHOST_PC=${tohost})"
  echo "    -> ${out}.riscv.verilog"
}

build_one fi-p-sum
build_one fi-p-cnt   -DFI_CHECK_CNT
build_one fi-p-mask2 -DFI_MASK=0x4

# F-1: interrupt-driven recovery through the PLIC (source fi_irq.S)
SRC="${SCRIPT_DIR}/fi_irq.S"
build_one fi-irq-single
build_one fi-irq-nested -DFI_EXP_LOG=$(( (16<<5) | 15 ))
build_one fi-irq-prio   -DFI_MIE_LATE -DFI_EXP_LOG=$(( (16<<5) | 15 ))
build_one fi-irq-prioeq -DFI_MIE_LATE -DFI_IO_PRIO=1 -DFI_EXP_LOG=$(( (15<<5) | 16 ))
build_one fi-irq-tmo    -DFI_NO_MIE -DFI_EXP_LOG=0
build_one fi-irq-wfi    -DFI_WFI -DFI_HMR_MODE=1 -DFI_EXP_LOG=16
# three priority levels: GPIO (ID 16) 3 > HMR (ID 15) 2 > UART0 (ID 3) 1
build_one fi-irq-prio3  -DFI_MIE_LATE -DFI_IO_PRIO=3 -DFI_HMR_PRIO=2 -DFI_UART_PRIO=1 -DFI_EXP_LOG=$(( (16<<10) | (15<<5) | 3 ))
# K-26: immediate mode with interrupts enabled; the IO interrupt arrives while
# the restore is running and must still be served exactly once (log = 16)
build_one fi-irq-immirq -DFI_HMR_MODE=1 -DFI_EXP_LOG=16

# K-27: recovery while the cores execute from the mask ROM (fetch through the
# BIU and the system memory bus instead of the ITCM port)
SRC="${SCRIPT_DIR}/fi_rom.S"
build_one fi-rom

# TMR memories (2026-10-08): three ITCM and three DTCM copies (source fi_mem.S).
# The testbench flips one bit in one RAM copy; the wrong copy is outvoted and
# the memory interrupt (PLIC ID 14) handler repairs the word.
SRC="${SCRIPT_DIR}/fi_mem.S"
build_one fi-mem
build_one fi-mem-nofault    -DFI_MEM_EXP_IRQ=0
build_one fi-mem-scrub      -DFI_MEM_SCRUB
build_one fi-mem-scrubclean -DFI_MEM_SCRUB -DFI_MEM_EXP_IRQ=0
# 2026-10-11: upset in one memory controller copy; memory error together with a core error
build_one fi-mem-ctl        -DFI_MEM_CTRL
build_one fi-mem-core       -DFI_MEM_HMR_MODE=1 -DFI_MEM_EXP_RCV=1
# SPI load flow only (run_spi_load.sh): repair by reloading from the SPI flash
build_one fi-mem-reload     -DFI_MEM_RELOAD_FLASH
build_one fi-mem-reloadall  -DFI_MEM_RELOAD_FLASH -DFI_MEM_RELOAD_ALL
# the fault targets of fi_mem.S are fixed offsets; stop if the code moved
for sym in "80000800 <mem_target_code>" "80000900 <mem_target_const>"; do
  grep -q "^${sym}:" "${GEN_DIR}/fi-mem.dump" || { echo "ERROR: fi-mem: ${sym} is not at its fixed address" >&2; exit 1; }
done

# F-1 in C: the same PLIC flow and variants as fi_irq.S (source fi_irq_c.c).
# Start-up code: env/p/rvtest_crt.S (stack in the DTCM, call main, pass/fail).
# -ffreestanding keeps main in .text; -msmall-data-limit=0 keeps the variables
# in .data/.bss, the only data sections env/p/link.ld knows.
SRC="${SCRIPT_DIR}/fi_irq_c.c"
CRT_SRC="${RVT_DIR}/env/p/rvtest_crt.S"
C_FLAGS="-O2 -ffreestanding -msmall-data-limit=0 -Wall -Wextra"
build_one fi-irqc-single
build_one fi-irqc-nested -DFI_EXP_LOG=$(( (16<<5) | 15 ))
build_one fi-irqc-prio   -DFI_MIE_LATE -DFI_EXP_LOG=$(( (16<<5) | 15 ))
build_one fi-irqc-prioeq -DFI_MIE_LATE -DFI_IO_PRIO=1 -DFI_EXP_LOG=$(( (15<<5) | 16 ))
build_one fi-irqc-tmo    -DFI_NO_MIE -DFI_EXP_LOG=0
build_one fi-irqc-wfi    -DFI_WFI -DFI_HMR_MODE=1 -DFI_EXP_LOG=16
# three priority levels: GPIO (ID 16) 3 > HMR (ID 15) 2 > UART0 (ID 3) 1
build_one fi-irqc-prio3  -DFI_MIE_LATE -DFI_IO_PRIO=3 -DFI_HMR_PRIO=2 -DFI_UART_PRIO=1 -DFI_EXP_LOG=$(( (16<<10) | (15<<5) | 3 ))
echo "==> done"

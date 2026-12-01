// =============================================================================
// fi_irq_c.c -- F-1 firmware in C: interrupt-driven TMR recovery through the PLIC
//
// Purpose : C version of fi_irq.S. Configure HMR in interrupt-driven mode
//           (RCV_EN | RCV_MODE | IRQ_EN) and the PLIC (hmr_plic_init, spec
//           REQ-F1.9), then run a checked computation while the testbench
//           injects a fault. Recovery starts in hardware when the trap handler
//           claims PLIC ID 15. The handler logs every claimed ID
//           (log = log << 5 | id), so the order of IO and HMR interrupts can be
//           checked. main() returns 0 only if the result, the HMR counters and
//           the claim order are correct; otherwise it returns the number of
//           the failed check.
//
// Trap    : trap_entry (hand-written register save, in this file) calls the C
//           handler trap_handler.
// Start-up: 02_tb/sw/riscv-tools/riscv-tests/env/p/rvtest_crt.S (sets sp to
//           the top of the DTCM, calls main, turns the return value into the
//           riscv-tests pass/fail ecall).
// Build   : 02_tb/sw/fi_tests/build_fi_tests.sh  (same variants as fi_irq.S)
//   fi-irqc-single : HMR fault only.                         expect log = 15
//   fi-irqc-nested : the IO IRQ (ID 16) handler is running
//                    when the HMR error is raised.           expect log = 16,15
//   fi-irqc-prio   : MIE kept off until both IO and HMR are
//                    pending; HMR prio 1 < IO prio 2.        expect log = 16,15
//   fi-irqc-prioeq : as prio but equal priority 1; ID 15
//                    wins the tie (spec REQ-F1.3).           expect log = 15,16
//   fi-irqc-wfi    : immediate mode (HMR_ENABLE = 1); the cores sleep in WFI,
//                    a PC fault is injected meanwhile, the IO IRQ wakes them.
//                                                            expect log = 16
//   fi-irqc-tmo    : MIE never enabled; the watchdog starts recovery after
//                    HMR_IRQ_TIMEOUT cycles.  expect log = 0, TIMEOUT = 1,
//                                             TMO_CNT = 1
//   fi-irqc-prio3  : three priority levels, GPIO 3 > HMR 2 > UART 1. MIE is
//                    kept off until GPIO (ID 16), HMR (ID 15) and UART0
//                    (ID 3) are all pending; the handlers must then run in
//                    the order GPIO, HMR, UART.            expect log = 16,15,3
//                    (UART has the lowest ID, so only the priority registers
//                    can put it last.)
//
// Registers reserved for the testbench (global register variables):
//   s0  (x8)  running sum       -- RF fault target of the testbench (+FI_REG=8)
//   s2  (x18) GPIO/UART handler work -- RF fault target of the nested case (+FI_REG=18)
//   s11 (x27) copy of the claim log -- testbench probe pw_claim_log_s11
// The program itself reads the claim log from memory (claim_log), because the
// compiler may not re-read a register variable that only an interrupt changes.
//
// Limitations: single hart, machine mode only, no nested interrupt handlers
//           (MIE stays 0 inside the handler). .bss is not cleared by the
//           start-up code, so every variable is written before it is read.
// =============================================================================

#include <stdint.h>

#ifndef FI_N
#define FI_N        600
#endif
#ifndef FI_EXP_LOG
#define FI_EXP_LOG  15
#endif
#ifndef FI_HMR_PRIO
#define FI_HMR_PRIO 1
#endif
#ifndef FI_IO_PRIO
#define FI_IO_PRIO  2
#endif
#ifndef FI_HMR_MODE
#define FI_HMR_MODE 7u           // RCV_EN | RCV_MODE | IRQ_EN (1 = immediate mode)
#endif
#ifndef FI_IO_SPIN
#define FI_IO_SPIN  300          // IO (GPIO) handler busy loop (iterations)
#endif
// FI_UART_PRIO (no default): when defined, UART0 (ID 3) is a third interrupt
// source with this priority.
#ifndef FI_UART_SPIN
#define FI_UART_SPIN 100         // UART handler busy loop (iterations)
#endif

#define REG32(addr)        (*(volatile uint32_t *)(addr))

// ---- HMR controller (APB, spec section 5) ----------------------------------
#define HMR_BASE           0x10012000u
#define HMR_ENABLE         REG32(HMR_BASE + 0x00)   // [0] RCV_EN [1] RCV_MODE [2] IRQ_EN
#define HMR_STATUS         REG32(HMR_BASE + 0x08)
#define HMR_ERR_CNT        REG32(HMR_BASE + 0x0C)
#define HMR_RCV_CNT        REG32(HMR_BASE + 0x10)
#define HMR_IRQ_TIMEOUT    REG32(HMR_BASE + 0x14)   // reset value 10000
#define HMR_TMO_CNT        REG32(HMR_BASE + 0x18)
#define HMR_ST_IRQ_PEND    (1u << 9)
#define HMR_ST_TIMEOUT     (1u << 10)
#define HMR_ST_BAD_MASK    (0x1Fu << 11)            // DRAIN_TMO, PERM[2:0], UNREC

// ---- PLIC -------------------------------------------------------------------
#define PLIC_BASE          0x0C000000u
#define PLIC_PRIORITY(id)  REG32(PLIC_BASE + 4u * (id))
#define PLIC_ENABLE0       REG32(0x0C002000u)
#define PLIC_THRESHOLD0    REG32(0x0C200000u)
#define PLIC_CLAIM0        REG32(0x0C200004u)       // read = claim, write = complete
#define HMR_IRQ_ID         15u
#define IO_IRQ_ID          16u                      // GPIO (gpioB)
#define UART_IRQ_ID        3u                       // UART0

// ---- CSR access -------------------------------------------------------------
#define MSTATUS_MIE        0x00000008u
#define MIE_MEIE           (1u << 11)
#define MCAUSE_M_EXT_IRQ   0x8000000Bu
#define csr_read(csr)      ({ uint32_t v_; __asm__ volatile ("csrr %0, " #csr : "=r"(v_)); v_; })
#define csr_write(csr, v)  __asm__ volatile ("csrw " #csr ", %0" : : "r"((uint32_t)(v)))
#define csr_set(csr, v)    __asm__ volatile ("csrs " #csr ", %0" : : "r"((uint32_t)(v)))
#define csr_clear(csr, v)  __asm__ volatile ("csrc " #csr ", %0" : : "r"((uint32_t)(v)))

#define DTCM_BASE          0x90000000u
#define SUM_EXP            ((uint32_t)(FI_N * (FI_N + 1)) / 2u)
#define DTCM_EXP           ((uint32_t)(FI_N * (FI_N + 1) * (FI_N + 2)) / 6u)

// ---- registers reserved for the testbench -----------------------------------
register uint32_t fi_sum        __asm__("s0");    // running sum S(i)
register uint32_t io_work       __asm__("s2");    // IO handler busy-loop counter
register uint32_t claim_log_reg __asm__("s11");   // copy of claim_log for the waveform

static volatile uint32_t claim_log;   // every claimed ID, 5 bits each, newest in [4:0]
static uint32_t env_mtvec;            // trap vector of the test environment

// -----------------------------------------------------------------------------
// Machine external interrupt handler, in C. Called by trap_entry below.
// Claiming ID 15 starts the TMR recovery in hardware: the claim load is in
// flight when recovery starts, and the drain phase lets it write back before
// the shadow registers freeze (spec REQ-F1.5), so `id` holds 15 afterwards.
// -----------------------------------------------------------------------------
__attribute__((used, noinline))
void trap_handler(void)
{
    uint32_t id;

    if (csr_read(mcause) != MCAUSE_M_EXT_IRQ) {
        // Not expected here. Give the trap vector back to the test environment
        // and return: the same instruction traps again and the environment
        // reports it.
        csr_write(mtvec, env_mtvec);
        return;
    }

    id = PLIC_CLAIM0;                         // claim (ID 15 -> recovery starts)
    claim_log     = (claim_log << 5) | id;
    claim_log_reg = claim_log;

    if (id == IO_IRQ_ID) {                    // GPIO handler work
        for (io_work = FI_IO_SPIN; io_work != 0; io_work--)
            __asm__ volatile ("nop");
    }
#ifdef FI_UART_PRIO
    else if (id == UART_IRQ_ID) {             // UART handler work
        for (io_work = FI_UART_SPIN; io_work != 0; io_work--)
            __asm__ volatile ("nop");
    }
#endif
    // id == HMR_IRQ_ID: nothing to do in software, the claim itself started
    // the recovery in hardware.

    PLIC_CLAIM0 = id;                         // complete
}

// -----------------------------------------------------------------------------
// Trap entry (installed in mtvec). Saves the caller-saved registers on the
// stack, calls trap_handler, restores them and returns with mret. It is written
// by hand instead of using __attribute__((interrupt)): that attribute also
// saves and restores s2 and s11, which would undo the handler's updates of the
// register variables above. s0, s2 and s11 are deliberately not saved here.
// -----------------------------------------------------------------------------
__attribute__((naked, aligned(64)))
void trap_entry(void)
{
    __asm__ volatile (
        "addi sp, sp, -64\n"
        "sw   ra,  0(sp)\n"
        "sw   t0,  4(sp)\n"
        "sw   t1,  8(sp)\n"
        "sw   t2, 12(sp)\n"
        "sw   a0, 16(sp)\n"
        "sw   a1, 20(sp)\n"
        "sw   a2, 24(sp)\n"
        "sw   a3, 28(sp)\n"
        "sw   a4, 32(sp)\n"
        "sw   a5, 36(sp)\n"
        "sw   a6, 40(sp)\n"
        "sw   a7, 44(sp)\n"
        "sw   t3, 48(sp)\n"
        "sw   t4, 52(sp)\n"
        "sw   t5, 56(sp)\n"
        "sw   t6, 60(sp)\n"
        "call trap_handler\n"
        "lw   ra,  0(sp)\n"
        "lw   t0,  4(sp)\n"
        "lw   t1,  8(sp)\n"
        "lw   t2, 12(sp)\n"
        "lw   a0, 16(sp)\n"
        "lw   a1, 20(sp)\n"
        "lw   a2, 24(sp)\n"
        "lw   a3, 28(sp)\n"
        "lw   a4, 32(sp)\n"
        "lw   a5, 36(sp)\n"
        "lw   a6, 40(sp)\n"
        "lw   a7, 44(sp)\n"
        "lw   t3, 48(sp)\n"
        "lw   t4, 52(sp)\n"
        "lw   t5, 56(sp)\n"
        "lw   t6, 60(sp)\n"
        "addi sp, sp, 64\n"
        "mret\n");
}

// hmr_plic_init (spec REQ-F1.9): HMR priority is below the IO (GPIO) priority.
// With FI_UART_PRIO the UART is a third source, below HMR in fi-irqc-prio3.
static void hmr_plic_init(void)
{
    PLIC_PRIORITY(HMR_IRQ_ID)  = FI_HMR_PRIO;
    PLIC_PRIORITY(IO_IRQ_ID)   = FI_IO_PRIO;
    PLIC_THRESHOLD0            = 0;
#ifdef FI_UART_PRIO
    PLIC_PRIORITY(UART_IRQ_ID) = FI_UART_PRIO;
    PLIC_ENABLE0               = (1u << HMR_IRQ_ID) | (1u << IO_IRQ_ID) | (1u << UART_IRQ_ID);
#else
    PLIC_ENABLE0               = (1u << HMR_IRQ_ID) | (1u << IO_IRQ_ID);
#endif
}

// Leave main: interrupts off and the environment trap vector back in place,
// so that the pass/fail ecall of the start-up code reaches the environment.
static int finish(int code)
{
    csr_clear(mstatus, MSTATUS_MIE);
    csr_write(mtvec, env_mtvec);
    return code;
}

int main(void)
{
    volatile uint32_t *dtcm = (volatile uint32_t *)DTCM_BASE;
    uint32_t i, chk, st;
    __attribute__((unused)) uint32_t t;

    csr_clear(mstatus, MSTATUS_MIE);
    claim_log     = 0;
    claim_log_reg = 0;
    env_mtvec     = csr_read(mtvec);

    // ---- 2: HMR mode (the testbench arms the fault on this write) -----------
    HMR_ENABLE = FI_HMR_MODE;
    if (HMR_ENABLE != FI_HMR_MODE) return finish(2);

    // ---- 3: watchdog default is 10000 cycles (REQ-F1.8) ----------------------
    if (HMR_IRQ_TIMEOUT != 10000u) return finish(3);

    // ---- PLIC and trap vector ------------------------------------------------
    hmr_plic_init();
    csr_write(mtvec, (uint32_t)&trap_entry);
    csr_set(mie, MIE_MEIE);                   // machine external interrupt enable
#if !defined(FI_NO_MIE) && !defined(FI_MIE_LATE)
    csr_set(mstatus, MSTATUS_MIE);
#endif

#ifdef FI_WFI
    // Sleep. The testbench injects a fault while the cores sleep and later
    // pulses the IO interrupt (ID 16) to wake them. A spurious wake-up after
    // the recovery is allowed, so wait for the IO handler.
    __asm__ volatile ("wfi");
    for (t = 200000u; t != 0 && claim_log == 0; t--)
        ;
#endif

    // ---- computation ----------------------------------------------------------
    fi_sum = 0;
    chk    = 0;
    for (i = 1; i <= FI_N; i++) {
        // HMR/TMR: keep the FI_REG=8 accumulator live in s0. GCC 13 can
        // otherwise compute into a temporary and later overwrite s0, erasing
        // an injected upset before it affects any observed operation.
        __asm__ volatile ("add %0, %0, %1" : "+r"(fi_sum) : "r"(i)); // S(i)
        dtcm[0] = fi_sum;
        chk    += dtcm[0];                    // sum of S(k)
#ifdef FI_MIE_LATE
        if (i == FI_N / 2)
            csr_set(mstatus, MSTATUS_MIE);    // both IRQs are pending by now
#endif
    }

#ifdef FI_NO_MIE
    // wait for the watchdog recovery (MIE stays off)
    for (t = 200000u; t != 0 && HMR_RCV_CNT == 0; t--)
        ;
#endif

    // ---- 4/5: computation results ---------------------------------------------
    if (fi_sum != SUM_EXP)  return finish(4);
    if (chk    != DTCM_EXP) return finish(5);

    // ---- 6: exactly one recovery ----------------------------------------------
    if (HMR_RCV_CNT != 1u) return finish(6);

    // ---- 7: claim order ---------------------------------------------------------
    if (claim_log != (uint32_t)(FI_EXP_LOG)) return finish(7);

    // ---- 8: IRQ_PEND cleared by the recovery (REQ-F1.7) -------------------------
    st = HMR_STATUS;
    if (st & HMR_ST_IRQ_PEND) return finish(8);

    // ---- 9/10: watchdog status ---------------------------------------------------
#ifdef FI_NO_MIE
    if (!(st & HMR_ST_TIMEOUT)) return finish(9);     // TIMEOUT flag set
    if (HMR_TMO_CNT != 1u)      return finish(10);
#else
    if (st & HMR_ST_TIMEOUT)    return finish(9);     // no timeout
    if (HMR_TMO_CNT != 0u)      return finish(10);
#endif

    // ---- 11: trap vector still points to the handler -----------------------------
    if (csr_read(mtvec) != (uint32_t)&trap_entry) return finish(11);

#ifdef FI_NO_MIE
    // ---- 12: K-25, no spurious HMR interrupt after a watchdog recovery ----------
    csr_set(mstatus, MSTATUS_MIE);
    for (t = 40u; t != 0; t--)
        __asm__ volatile ("nop");
    csr_clear(mstatus, MSTATUS_MIE);
    if (claim_log != 0u) return finish(12);           // no interrupt may have been taken
#endif

    // ---- 13: no drain timeout, no core masked, no unrecoverable flag --------------
    if (HMR_STATUS & HMR_ST_BAD_MASK) return finish(13);

    return finish(0);
}

# MPFS-DISCO-KIT Bank-0 bring-up

This profile targets MPFS095T-1FCSG325E using the publicly documented Rev2
Discovery schematic. The DigiKey product link confirms the SKU, not the PCB
revision of a delivered unit. Compare the physical kit marking with the source
reference before programming. `board.sdc` targets RTL clock boundaries for synthesis; `board_impl.sdc` targets the mapped divider Q pins for physical timing. `reference.json` records official schematic
checksums and the pin table; `bank0.pdc` contains all 11 physical port bindings.

Only Bank 0 at 1.8 V is used. Bank 1, its selectable voltage/J45, DDR, Ethernet,
MSS I/O, the Raspberry Pi header and mikroBUS are not used by this first profile.
Seven active-high user LEDs are connected; LED8 belongs to MSS Bank 2 and is
excluded. The hardware INIT primitive holds reset until the fabric, HSIO and
memory initialization monitors are ready. Divider reset and external-button
reset deassertion are synchronized to the 50 MHz reference.

- Reference clock: R18, 50 MHz; CPU input clock = reference / 4 = 12.5 MHz.
- LF clock: reference / 1526, approximately 32765.4 Hz; not a precision RTC source.
- SW2: U18, active-low reset button, with reset stretching in the wrapper.
- FPGA UART RX: W21, receives FTDI channel-D TXD.
- FPGA UART TX: Y21, drives FTDI channel-D RXD.
- LED1..7: T18, V17, U20, U21, AA18, V16, U15.

The GPIO-A UART0 mux uses bits16/17; GPIO-B bits0..6 drive LEDs. Other E203
peripherals remain part of the RTL SoC but are not connected to external pins
by this profile. This is a fabric soft-CPU image, not the Linux MSS platform.

`sw/discovery/boot.S` executes directly from a generated logic ROM at 0x1000.
Only the staged copy of `sirv_mrom.v` is replaced. Canonical E203 ROM/RAM and
all prior CPU/SoC evidence stay separate. No ITCM initialization, external QSPI
flash or loader is required. The application initializes its own DTCM buffers,
checks CSR/RAM, acknowledges safe boot, copies/verifies 16 words by DMA, and
claims/completes PLIC16 before printing `TMR-DISCO PASS` followed by CR/LF.
Failure enters a red-status loop printing `TMR-DISCO FAIL` where UART is usable.

Expected status after programming/reset:

- USB UART channel D, 115200 baud, 8 data bits, no parity, one stop bit, no flow
  control. Actual divider baud is approximately 114679 (−0.45%).
- LED1 and LED2 on after self-test; LED3 toggles at roughly half-second intervals.
- Firmware-detected failure lights LED7. Supervisor fail-safe overrides LEDs off
  and holds UART TX at idle high; it is distinct from the firmware-failure code.

From `RISCV/polarfire_tmr/`, use a fresh preparation directory:

```sh
python3 scripts/build_discovery.py --work build/discovery-new \
  --prefix /home/buildmachine/AMD/2026.1/gnu/riscv/lin/bin/riscv64-unknown-elf-
python3 scripts/build_discovery.py --work build/discovery-new --stage simulate
python3 scripts/build_discovery.py --work build/discovery-new --stage implement
```

The simulator uses the installed Microchip `INIT` model, the exact physical
clock dividers, the ROM binary and board top. It decodes the UART TX pin and
checks LED pass status on power-up and after a button reset. It does not wait
half a second to check the heartbeat period, and does not emulate physical
voltage, a USB programmer or radiation. All immutable input hashes are checked
before running a stage. Changed inputs require fresh preparation/evidence.

Implementation runs synthesis, place-and-route, timing analysis, then exports a
FlashPro Express programming job only when the timing tool reports constraints
met. This tool state must be read together with timing coverage, clock and pin
reports. No device programming command is invoked. A programming file is not
proof that a board was programmed or that a physical test passed.

For programming on a host PC, use Microchip FlashPro Express and the kit's
onboard FlashPro5 through USB-C J4, following Appendix A of the official User
Guide. Open/import the exported `.job`, select the onboard programmer, and run
PROGRAM. Open UART channel D first or press SW2 after opening the terminal to
repeat the banner. The build server currently has no visible kit/FlashPro USB
connection; hardware programming and UART observation occur on the host PC.

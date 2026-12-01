# MSS Linux fault-injection collector

This directory targets the hard U54 Linux processor of the **PolarFire SoC Discovery Kit**. The RV32 TMR DUT remains in fabric. Full design notes, register/event ABI and validation limits: `docs/mss-fault-injection.md` at the archive root.

## Build the Linux-capable FPGA platform

From `RISCV/polarfire_tmr/`:

```sh
git clone https://github.com/polarfire-soc/polarfire-soc-discovery-kit-reference-design.git build/discovery-reference
git -C build/discovery-reference checkout f09b6e0d545c69406dd1e3b4582c3827d6d79efd
python3 scripts/prepare_mss.py --reference build/discovery-reference --work build/mss-lab --generate
```

For component synthesis, `build_libero.py --top lab` creates a block project: APB ports remain internal signals, avoiding package I/O allocation. Staging qualifies header include paths because Libero HDL-core extraction does not use Synplify include-path options.

The script preserves vendor DDR, SD, Ethernet and boot platform connectivity and inserts a FIC3 APB interposer at `0x40010000`. It generates a project; it does not program a board. Install the reference design's required vendor IP into the Libero vault first. On 14 November 2026, full generation and Synplify mapping passed with real vendor IP; Libero resumed SYNTHESIZE using valid compile-point databases after an interrupted orchestration. The mapped netlist contains hard MSS and all three TMR CPU/storage replicas. This supersedes the earlier missing-IP generation blocker. It does not establish timing closure, board Linux boot or SCP operation.

For the verified server environment, use the extracted MegaVault and private i386 runtime described in `docs/polarfire-install-simulation.md`, section 8. With a working private X display and these paths set, run in a fresh output directory:

```sh
DISPLAY=:201 python3 scripts/prepare_mss.py \
  --reference build/discovery-reference --work build/mss-real-ip-new \
  --offline --vault "$vault" --pf-ccc-version 2.2.222 \
  --legacy-runtime "$runtime" --synthesize
```

The recorded run is `build/mss-imported-04/`; its audit is `docs/data/mss-lab/mss-system-synthesis.json` at the archive root. MegaVault and host runtime caches are build artifacts and must be prepared on a new server. Do not add the i386 library paths globally to your login environment.

Follow the official Discovery Kit Linux reference flow for HSS, boot image, U-Boot and SD filesystem. Match HSS/DTB to the generated MSS configuration and your BSP. FIC3 must be clocked, released from reset and accessible from the U54 address space. No Linux boot image is fabricated by this repository.

## Build collector, driver and DT overlay

Use the cross compiler and **configured kernel build tree matching the board kernel**. Store outputs in `build/`, for example:

```sh
mkdir -p build/linux-tools
riscv64-linux-gnu-gcc -O2 -Wall -Wextra -Werror -std=c11 \
  linux/tmro_collect.c -o build/linux-tools/tmro_collect
mkdir -p build/linux-tools/module
cp linux/tmro_uio.c build/linux-tools/module/
printf 'obj-m += tmro_uio.o\n' > build/linux-tools/module/Makefile
make -C /path/to/board/kernel/build M="$PWD/build/linux-tools/module" \
  ARCH=riscv CROSS_COMPILE=riscv64-linux-gnu- modules
dtc -@ -I dts -O dtb linux/tmro-lab.dts -o build/linux-tools/tmro-lab.dtbo
```

The current ABI requires a kernel with 4 KiB pages. Kernel requirements: `CONFIG_UIO`, device tree, MPFS clock driver, module support if using `.ko`. The custom polling UIO driver claims the register page and enables FIC3 via the Linux clock API. No interrupt is connected to the MSS; collection polls FIFO. Do not also bind `generic-uio` to the same node. Root DT must expose symbols (`-@`) including `clkcfg` for this overlay; otherwise merge the equivalent node directly into the BSP DTS and rebuild its DTB. Apply the overlay using the BSP-supported boot mechanism; no universal configfs overlay interface is assumed. Copy the matching module onto the board and load it before collection.

The driver can access hardware only after valid FPGA configuration and HSS/FIC initialization. Its successful compilation does not prove board clock/reset connectivity. A missing or unclocked APB slave can stall an MMIO access.

## Prepare the DUT program

The collector accepts raw little-endian RV32 binary starting at `0x80000000`, up to 64 KiB. To use the existing critical-control fixture:

```sh
python3 scripts/prepare_lab_image.py \
  --input ../e203_tmr/e203_tmr/sw/images/critical-control.riscv.verilog \
  --out build/linux-tools/critical-control.bin
```

The converter accepts the shared `objcopy -O verilog` **byte** image and records input/output hashes. To rebuild its source, use the canonical `sw/fi_tests/build_critical_control.sh` with a RISC-V toolchain and the existing documented firmware flow. The lab build uses the retained entry register as its reset vector, so a fail-safe reboot restarts the loaded ITCM image rather than fetching from the absent QSPI device. The example campaign runs a zero-fault baseline, one-fault recovery and two-fault fail-safe/reboot trial. `expect` selects the independent PI/scenario verifier; collector `-N` selects zero mutations. The collector requires F-7 capability bits 0..3 (`0xF`) at offset `0xCC` before any MMIO write. The example campaign expects that fixture's ready/critical/boot markers and memory signature; a different application must implement an equivalent contract or adapt the collector.

## Run on MSS Linux

Deploy `tmro_collect`, `run_campaign.py`, `analyze_events.py`, `pi-plan.example.json` and the converted `critical-control.bin` under `/opt/tmro/`. Deploy and load the matching kernel module separately. Choose a writable persistent filesystem such as the SD data partition; `/data` below is an example and must already be mounted.

```sh
insmod /lib/modules/$(uname -r)/extra/tmro_uio.ko
cat /sys/class/uio/uio*/name
# Select the device whose name is tmro-fi; uio0 is only an example.
mkdir -p /data/tmro
python3 /opt/tmro/run_campaign.py --collector /opt/tmro/tmro_collect \
  --verifier /opt/tmro/analyze_events.py --plan /opt/tmro/pi-plan.example.json --uio /dev/uio0 \
  --out /data/tmro/campaign-001
```

Run with access to the UIO device and output filesystem. Collector takes an advisory exclusive lock to prevent two cooperating collectors from sharing a device. It refuses mismatched ID/ABI before issuing MMIO writes and refuses an existing output directory. The campaign stops after an invalid trial; investigate a bus/TCM timeout and reset fabric before retrying. Kernel driver unbind or global fabric reset during collection invalidates the acquisition.

Outputs:

```text
campaign-001/
  plan.json, system.json, campaign.json, sha256.json
  hardware-manifest.json             # if --hardware-manifest supplied
  trial-0001.log
  trial-0001/
    dut.bin, events.bin, metadata.json, memory.csv
  trial-0002.log
  trial-0002/...
```

`memory.csv` is a majority-voted post-observation DTCM snapshot. It is not three independent replica dumps. Firmware copy is present when `-l` was used; memory snapshot can be absent on a failed trial. `metadata.json` reports acquisition validity and leaves `dut_functional_pass` null. `verification.json` separately reports `dut_functional_pass` using the independent PI/scenario oracle, executed by the campaign on U54 or rerun on the host. A successful job after reboot is distinct from completing the interrupted job.

`--hardware-manifest` should point to the build provenance JSON corresponding to the **actual programmed** bitstream. Keep that build's final programming-file hash alongside the campaign; the software cannot discover FPGA bitstream identity by itself.

## Host PC: USB–Ethernet and SCP

Connect the PC's USB–Ethernet adapter to the kit's RJ45 port. Kit USB-C provides programming/debug/UART, not the Ethernet gadget in this workflow. Configure addresses on the PC adapter and board Ethernet interface on the same subnet, or use DHCP. Enable the BSP's SSH service and provision your own account/key. Verify normal SSH connectivity before fetching results; do not disable host-key verification.

After the campaign exits:

```sh
python3 RISCV/polarfire_tmr/host/fetch_results.py \
  --host user@192.168.10.2 --remote /data/tmro/campaign-001 \
  --out results/campaign-001
python3 RISCV/polarfire_tmr/host/analyze_events.py \
  results/campaign-001/campaign/trial-0001 --pi --out results/pi-001.json
```

For an older Dropbear server without SFTP support, add `--legacy-scp`. Fetch verifies all files against `sha256.json` and rejects missing/extra/corrupted files. The manifest detects accidental transfer/storage corruption; it is not an authenticated signature against an attacker controlling the board.

## Tests on the server

```sh
python3 scripts/run_lab_tests.py --top tb_rf_lab --work build/rf-test-new
python3 scripts/run_lab_tests.py --top tb_lab --work build/apb-test-new
python3 scripts/run_lab_tests.py --top tb_apb_router --work build/router-test-new
python3 scripts/run_lab_tests.py --top tb_lab_soc --work build/soc-test-new
python3 scripts/prepare_lab_image.py \
  --input ../e203_tmr/e203_tmr/sw/images/critical-control.riscv.verilog \
  --out build/pi.bin --hex build/pi.hex
python3 scripts/run_lab_tests.py --top tb_lab_pi --image build/pi.hex --work build/pi-single-new
python3 scripts/run_lab_tests.py --top tb_lab_pi --image build/pi.hex --double --work build/pi-double-new
TMRO_RTL_EVENTS=build/soc-test-new/events.hex \
TMRO_COLLECTOR="$PWD/build/linux-tools/tmro_collect-native" \
  python3 -m unittest discover -s tests -v
```

The SmartDesign API test can run without vendor MSS IP:

```sh
python3 scripts/test_mss_overlay.py --work build/overlay-api-new
```

It replaces vendor interfaces with explicit stubs and checks the actual integration Tcl/HDL-core extraction. It does not test real MSS/DDR/Ethernet connectivity or Linux boot.

Build `tmro_collect-native` with host `gcc` for the last test. Software tests consume explicitly identified RTL-generated events; they do not represent board acquisitions. Rebuild `tb/lab_smoke.hex` with `RISCV_PREFIX=... bash sw/build_lab_smoke.sh` after changing the smoke assembly. All new test tops are listed in `sim/lab-cases.txt`; canonical `sim/cases.txt` still drives the original application regressions.

## F-6 buildable deployment bundle

```sh
python3 scripts/build_linux_bundle.py --cc /path/to/riscv64-linux-gnu-gcc \
  --sysroot /path/to/sysroot --image build/linux-tools/critical-control.bin \
  --work build/linux-bundle-new
```

Extract `tmro-linux.tar.gz` into `/opt/` on the board. The static collector is RV64 Linux; the DUT binary is RV32 bare-metal. Build the included `tmro_uio.c`/Makefile using the exact configured board kernel and deploy its `.ko` separately. The DT overlay, HSS and FPGA image must match the board platform. The loader watchdog quarantines a lost request/response after 65,536 DUT cycles; reset the lab/fabric before retrying. A DUT reset does not clear quarantine.

For repeatable RTL-versus-software checks, run `tb_lab_pi` with `+BASELINE`, no extra option, and `--double`, then apply `scripts/verify_lab_trial.py --trial RUN_DIR --expect baseline|single|double`. The testbench exports actual event words, majority-read DTCM and metadata for the same oracle used on Linux. These are RTL results, not Linux boot or board measurements.

The full 13-test software check additionally supplies the three verified RTL directories:

```sh
TMRO_RTL_EVENTS="$PWD/build/mss-linux-f6-soc/events.hex" \
TMRO_COLLECTOR="$PWD/build/mss-linux-f6-collect" \
TMRO_PI_BASELINE="$PWD/build/mss-linux-f6-baseline7" \
TMRO_PI_SINGLE="$PWD/build/mss-linux-f6-single7" \
TMRO_PI_DOUBLE="$PWD/build/mss-linux-f6-double7" \
  python3 -m unittest discover -s tests -v
```

Those directories are examples from the recorded F-6 run; produce equivalent fresh runs on a new server. Without the three PI paths, the four new campaign tests explicitly skip. The replay collector in that software test replaces only UIO transport and reuses actual RTL outputs; it is not execution on U54.

The collector seeds the fixture boot counter from the held previous boot marker and waits for the new expected counter before accepting READY. This prevents a retained RF marker from qualifying a repeated load/launch. The `tb_lab_pi +BASELINE +RELOAD` case exercises two launches on the same DUT with a newly seeded counter.

QUIET is a CPU quiescence indication. Applications using autonomous DMA must finish or abort it before handing off for reload or a DTCM snapshot; the PI fixture never starts DMA. Concurrent DMA/reload is not validated by this campaign.

## F-7 domains and MSS tooling

Use the F-7 collector with capability 0xF hardware. `-d 1 -a 0x340` selects CSR;
`-d 2/3 -a BYTE_OFFSET -M MASK -t 0` selects quiesced ITCM/DTCM. Mask 0 is a
read-only replica probe for RAM. Memory trials stay held and skip PI snapshots;
`-L -N -I` launches the retained firmware without rewriting memory. Do not use
`-l` to evaluate persistence of a previous ITCM mutation, since it reloads code.
`csr-plan.example.json` supplies PI baseline/single/double CSR scenarios.
The bundle also contains `mss_ecc_campaign.py` and a static RV64
`mss_cache_workload`. The separate host `mss_debug_inject.py` needs a real,
verified OpenOCD hard-U54 target. Hardware/kernel requirements and evidence
limits are in archive `docs/extended-fault-injection.md`.

## F-8 application message endpoint

The separate `tmro-ipc` UIO node at `0x40011000` connects to the voted CPU APB endpoint at `0x10012800`. `tmro_ipc_client.c` and `include/tmro_ipc_protocol.h` implement the bounded request/reply protocol, with epoch/sequence/CRC validation. Build RV32 firmware with `scripts/build_ipc_firmware.py` and the static RV64 deployment package with `scripts/build_ipc_bundle.py`. Each client invocation starts a new session; a timeout or reset is reported without automatically replaying the command. The existing FI aperture remains `0x40010000`. The updated overlay exposes both independent UIO devices using the same managed-clock driver.

See [protocol, deployment and evidence](../../../docs/linux-tmr-ipc.md). Linux and board execution remain unverified; RTL service tests use an APB host model.

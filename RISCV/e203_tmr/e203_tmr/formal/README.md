# Control fault injection

Run from the hardware project root:

```bash
scripts/formal/bootstrap_tools.sh
python3 scripts/formal/run_control_fi.py --timeout 240
```

The runner executes 25 bounded queries: 12 controller (three modes), nine
shadow/restore and four scrubber. Five are no-fault controls. Each fault query
symbolically selects one bit in a named register and one clock edge in its
window; these are not 20 random injection samples. Counterexamples return exit
1 and are replayed on RTL with Icarus. Results include `BOUNDED_PASS`,
`COUNTEREXAMPLE`, `TIMEOUT`, `ERROR`, cover reachability and replay verdicts.
No `BOUNDED_PASS` is an unbounded proof or an estimate of radiation reliability.

`controller.sv`, `shadow.sv` and `scrubber.sv` contain independent protocol
monitors. `common.svh` constrains a maximum of one active-edge upset. The runner
lowers the actual RTL, inserts XORs after FF hold muxes, and checks the mutated
netlist with Yosys SMTBMC/Z3. It never edits production RTL. The full RF/CSR
shadow modules are included; only their external functional inputs are tied off.

Replay reads the counterexample VCD, drives the same inputs, deposits the upset
after the matching active edge, and compares the monitor's error bits at every
sample. Icarus compatibility copies expand one controller enum ternary to
if/else and change a positive RF constant's type from `int unsigned` to
`integer`; general-library simulation assertions are disabled. Functional RTL
logic is otherwise unchanged. Original RTL is also exercised with Vivado in
`sim/control_fi_cases.txt` (separate system-level scenarios, not exact CEX replay).

See `../../../../docs/control-formal-testing.md` for assumptions, property bits,
commands, collected results, limitations and the distinction from the paper's
phase/FSM/dichotomy methodology.

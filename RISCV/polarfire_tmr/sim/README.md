# Shared test inventory

The authoritative `group|tag|image|plusargs` inventory remains at
`../../e203_tmr/e203_tmr/sim/cases.txt` relative to this directory. The new
runner reads it directly, including ISA, CPU, architectural signatures, fault
injection, SPI boot, retained fail-safe and PI follow-up cases. Positive RV32A
cases are excluded only for the RV32IMC TMR-oriented profile.

Use `scripts/generate_cases.py` to export all existing benchmark and qualified
stored-state plans. No former fault test is silently dropped because its name
or image belongs to another tool.

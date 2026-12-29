# Programmable Up-Down Counter (UDC)

An 8-bit up-down counter in Verilog, programmed through four registers on a shared bidirectional data bus, with a self-checking testbench.

Each cycle counts from the preload value up to the upper limit, down to the lower limit, and back to preload. The cycle repeats for the programmed number of times, then `ec` pulses for one clock.

![Block diagram](docs/block_diagram.png)

## Design

| Block | What it does |
|---|---|
| Register file | Four 8-bit registers, written synchronously, read back over a tri-state bus |
| Start detector | Mealy FSM that detects a 0-1-0 pattern on `start` |
| Error check | Sets `err` if the preload value is outside the limits when a start is detected |
| Counting FSM | `IDLE` → `UPCOUNT1` → `DOWNCOUNT` → `UPCOUNT2` |

### Registers

| {a1,a0} | Register | Reset value |
|---|---|---|
| 00 | PLR: preload | `8'h00` |
| 01 | ULR: upper limit | `8'hFF` |
| 10 | LLR: lower limit | `8'h00` |
| 11 | CCR: cycle count | `8'h00` |

### Ports

| Signal | Direction | Width | Description |
|---|---|---|---|
| `clk` | input | 1 | Clock |
| `ncs` | input | 1 | Chip select, active low. When high, the whole design freezes, including reset |
| `reset` | input | 1 | Synchronous reset, active high |
| `nwr`, `nrd` | input | 1 | Write and read enables, active low |
| `a1`, `a0` | input | 1 | Register select |
| `din` | inout | 8 | Data bus. Read data is valid after the next clock edge |
| `start` | input | 1 | Start line, 0-1-0 pattern |
| `cout` | output | 8 | Count value |
| `dir` | output | 1 | 1 = up, 0 = down |
| `err` | output | 1 | Preload is outside the limits |
| `ec` | output | 1 | End of count, high for one clock |

### Behaviour at the edges

- **Limits equal:** PLR = ULR, PLR = LLR and all three equal are legal, and the count does not overshoot.
- **CCR = 0:** a start gives `cout` = 0 and an immediate `ec` pulse, with no counting.
- **Second start while counting:** the count continues undisturbed.

## Example: PLR = 2, ULR = 3, LLR = 1, CCR = 2

`cout` runs 2, 3, 2, 1, 2, 3, 2, 1, 2, then `ec` pulses.

## Verification

The testbench runs stimulus, a reference model and a comparator in parallel. On every clock after the first reset it compares the outputs, the four registers and the read data with the model.

All 29 tests pass in Icarus Verilog.

## Run it

Needs [Icarus Verilog](https://steveicarus.github.io/iverilog/) and `make`.

```sh
cd sim
make                    # all 29 tests
make TC=20              # one test
make TC=20 VERBOSE=1    # print every clock
make TC=20 DUMP=1       # write udc.vcd
```

In ModelSim or QuestaSim:

```sh
vlib work
vlog rtl/udc_modified.v tb/tb_udc_modified.v
vsim -c tb_udc_modified -do "run -all; quit"
```

## Known limitations

- The limits are read live. Lowering ULR below the current count makes the counter climb to 255 and wrap before it turns around (test 28).
- A second start while counting still re-runs the error check, so `err` can go high mid-count if the limits have been changed.
- The reference model uses the same phase structure as the RTL, so it is not a fully independent check.

## Files

```
rtl/udc_modified.v       design
tb/tb_udc_modified.v     testbench
sim/Makefile             simulation
docs/                    block diagram
```

## Author

Sanidya Benarjee Yajjala

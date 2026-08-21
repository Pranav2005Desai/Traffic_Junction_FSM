# Traffic junction FSM controller

A sensor-actuated traffic signal controller for a four-way intersection,
written in SystemVerilog and targeting the Digilent Basys 3.

The controller is a seven-state Moore machine. Each green phase runs a
minimum time, then extends itself while vehicles keep arriving, up to a
hard ceiling that guarantees the other axis cannot be starved.
Pedestrian calls are latched and served during the all-red phase for
their axis, so a button press never interrupts a running green.

```
INIT ──► NS GREEN ──► NS YELLOW ──► ALL RED 1 ──┐
  ▲                                (peds N-S)   │
  │                                             ▼
  │      ALL RED 2 ◄── EW YELLOW ◄── EW GREEN ◄─┘
  │      (peds E-W)         │
  └──────────┴──────────────┘
                   any state ──► FAULT (flashing red, reset to recover)
```

## Layout

| Path | Contents |
| --- | --- |
| `rtl/traffic_pkg.sv` | State enum, lamp encoding, sensor structs, default timings |
| `rtl/traffic_controller.sv` | The FSM itself — board independent, fully parameterised |
| `rtl/tick_gen.sv` | Clock divider producing the one-second tick |
| `rtl/debouncer.sv` | Synchroniser and settle counter for the pushbuttons |
| `rtl/seven_seg.sv` | Four-digit multiplexed display driver |
| `rtl/traffic_top_basys3.sv` | Board wrapper: pins, LED map, display |
| `tb/tb_traffic_controller.sv` | Self-checking testbench, 40 checks |
| `tb/tb_traffic_top.sv` | Board-level smoke test, 25 checks |
| `constraints/basys3.xdc` | Pin, clock and timing constraints |
| `docs/architecture.md` | State table, timing parameters, design rationale |

## Quick start

Requires Verilator 5.0 or later and, optionally, GTKWave.

```bash
make          # lint the RTL, then run both testbenches
make lint     # strict lint only
make sim      # controller testbench
make sim-top  # board smoke test
make wave     # open the controller waveform
make help     # every target
```

A passing run ends with:

```
  checks run : 40
  failures   : 0
  RESULT     : PASS
```

## Board usage

Program `traffic_top_basys3` with `constraints/basys3.xdc`.

**Switches — vehicle detectors.** Each approach has three loops: `S1`
nearest the stop line, `S2` mid-distance, `S3` furthest back.

| Switches | Approach |
| --- | --- |
| `sw[2:0]` | North, S1 / S2 / S3 |
| `sw[5:3]` | South, S1 / S2 / S3 |
| `sw[8:6]` | East, S1 / S2 / S3 |
| `sw[11:9]` | West, S1 / S2 / S3 |
| `sw[15]` | Conflict monitor trip — forces the fault state |

**Buttons.** `btnC` resets. `btnU`, `btnD`, `btnR`, `btnL` are the
pedestrian call buttons for north, south, east and west.

**LEDs.** `led[2:0]` is the north-south lamp as `{green, yellow, red}`
and `led[5:3]` is east-west. `led[6]` and `led[7]` are the walk
indications, `led[10:8]` is the state number, and `led[15]` is the fault
flag.

**Display.** The left digit shows the state number, or `F` when faulted.
The right pair counts seconds elapsed in the current phase.

Things worth trying on hardware: flip `sw[1]` on and off during a
north-south green and watch the countdown stretch; hold every north and
south switch on and watch it stop dead at 60 seconds anyway; press a
pedestrian button mid-green and watch the call sit latched until the
all-red phase arrives.

## Design notes

**The FSM is tick-synchronous.** Phase transitions are evaluated only on
the one-second tick, and against the count that tick is about to
produce. A phase parameterised as `T` seconds therefore lasts exactly
`T` ticks. Evaluating against the pre-increment count instead is an easy
mistake and makes every phase run one second long.

**Only `S2` and `S3` grant extensions.** The nearest sensor sees the
standing queue discharging, which the minimum green already covers.
Letting `S1` re-trigger extensions would hold the phase open for traffic
that is already leaving.

**Extension locks out after a gap.** Once `T_GAP` consecutive quiet
seconds pass, no further extension is granted for that phase. Without
this, a slow trickle of arrivals could ratchet the green open
indefinitely, right up to the ceiling, every cycle.

**A pedestrian press is never lost.** A call arriving during the phase
that would serve it is held in a pending bit and served one cycle later
rather than dropped. Dropping it means the pedestrian presses the button
and nothing ever happens.

**The fault state is latching and kills green immediately.** A conflict
monitor trip does not politely wait for a yellow. Recovery is by reset
only, which is the behaviour a real controller wants: whatever tripped
the monitor should be investigated, not cleared automatically.

The signal head conflict interlock is enforced in hardware by the state
encoding — the lamps are decoded from the state register alone, so two
conflicting greens are not representable. On a real installation this
still belongs behind an independent conflict monitor, which is what the
`ext_fault_i` input models.

See `docs/architecture.md` for the full state table and timing
parameters.

## Licence

MIT. See [LICENSE](LICENSE).

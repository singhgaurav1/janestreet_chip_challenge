# Area budget (2026-11-18, budget raised 2026-11-21)

## Area cuts that keep every function (2026-12-12)

Measured with `syn/chip/synth_chip.sh flat`, which reproduces the layout
flow's synthesis (0.793 vs 0.786 mm² on the same RTL, same 1,821 tie cells).
**0.793 → 0.712 mm² of cells (−10 %)**; tie cells 1,821 → 275.

| Change | Saves | Why it keeps behaviour |
|---|---|---|
| PE instruction memory in latches behind the per-word clock gates, written from a staging flop | ~26k µm² (latch 30.8 vs flop 49.0 µm², no tie cell) | The latch opens in the first half of the cycle after the write and copies the staging flop, so readers see the new word from the next cycle, as with flops |
| PE configuration registers: one clock gate per register | ~13k µm² (744 enable muxes) | Same register, written on the same edge |
| PE FIFO words: one clock gate per word, with reset | ~9k µm² (8 FIFOs, 5.3k → 4.1k each) | Same storage; the reset only defines the power-up value |
| INSTR read (engine register 0x08) uses the engine's own fetch port | 8.4k µm² (measured alone) | Same value: `imem[ORIGIN + PC]` of that engine |
| Ibex `RV32MSlow` | 19k µm² | Same instructions; a multiply takes more cycles |
| Ibex `RV32Zca` | 6k µm² | GCC's rv32imc emits plain C only, never Zcb/Zcmp |

PE block 182k → 113k µm² (hierarchical synthesis). Ibex keeps the flop register file: the latch one
(−33k µm²) failed our Icarus and Verilator firmware tests, and upstream says it
cannot be simulated with Verilator, so the firmware sign-off could not cover it.

Biggest remaining blocks: 4 engines × ~86k µm², PE block 113k (mostly the five
64:1 instruction read ports), Ibex register file 94k. Further cuts there change
the ISA or the engine count (options below).

**Layout run with these cuts (GitHub run 48903540062):**

| Step | Result |
|---|---|
| Synthesis | 0.714 mm² of cells (was 0.786) |
| Placement | 76 % after detailed placement, 79.5 % after CTS (78 % as the global placer counts it) |
| Routing estimate | still 31–37 % of routing tiles over capacity, worst 0.5 % at 2.3–3.1× (total overflow 2,348 → 1,696) |
| Setup after CTS (slow corner, 16.67 ns) | WNS −8.4 ns, 3,234 failing endpoints |
| End | the setup repair ran for 5 h 45 min (WNS −4.5 ns at iteration 500) and GitHub stopped the job at its 6-hour limit |

**Routability check without timing repair (run 48940264679, branch `exp/route-only`):**
global routing finished congested. Routing demand is 116 % of the available tracks
(Metal2 108 %, Metal3 140 %, Metal4 94 %; 131k overflow), and detailed routing
stopped at once (`DRT-0218`, guides left unconnected by the overflow). Even
without timing repair, the flow added 0.060 mm² of slew/fanout buffers and
0.046 mm² of clock buffers (0.820 mm² of cells in total). Bringing demand to
~85 % of supply means about 30 % less wiring, i.e. roughly 0.2 mm² less
logic (estimate, assuming wiring scales with logic).

So the 10 % cut helps but does not make the chip routable, and 60 MHz at the
slow corner is far off. The flow routes signals on Metal2–Metal4 only
(`set_routing_layers -signal Metal2-Metal4` in the log), which usually limits
fill to ~50 % (estimate). Reaching that needs
~0.18 mm² less logic: Ibex `micro` plus 3 engines, or `micro` plus the ISA
trims and more (owner and architecting decisions, table below).

## First full-chip layout run (2026-12-11): places, does not route

GitHub run 48861684043 on `rtl/full-chip-layout` (everything on main: Ibex
`small`, 4 engines, 4 KiB SRAM), with the synthesis fix below.

| Step | Result |
|---|---|
| Synthesis (`AREA 0`) | 0.786 mm² of standard cells + 0.140 mm² SRAM macro (was 1.459 mm² with the default `DELAY 4`) |
| Global placement | core 1.208 mm²; 1.060 mm² free after the macro; cells fill 74 % (86 % as the placer counts it, with pin-density padding) |
| Routing estimate during placement | 34–36 % of routing tiles over capacity; worst 0.5 % at 3.2× capacity |
| Timing after CTS (slow corner, 16.67 ns) | setup WNS −6.5 ns, repaired to −0.75 ns (467 endpoints still failing) |
| Hold | 4,875 failing endpoints; the hold buffers did not fit, so detailed placement failed (`DPL-0033`) and the run stopped |

**The full design does not fit the die.** 8×4 is the largest Tiny Tapeout tile
size for this process, so the design has to shrink. A usual routable target is
~60–65 % cell fill (estimate, not yet measured on this design), i.e. roughly
0.64–0.69 mm² of cells, about **0.10–0.15 mm² less** than now.

Why the earlier runs failed: LibreLane 3.1's default `SYNTH_STRATEGY` is
`DELAY 4` (the config comment wrongly said `AREA 0`). It added ~0.52 mm² of
ABC buffers and mapped 5 buffers onto `IOPadOut4mA` pad cells (0.072 mm²).
`src/config.json` now sets `AREA 0`, excludes `sg13cmos5l_IOPad*` and lets
LibreLane derive the placement density.

Savings of the remaining options, pre-layout (the Ibex figure is measured;
the others are estimated from the block breakdown below):

| Option | Saves | Whose decision |
|---|---|---|
| Ibex `micro` (RV32EC) instead of `small` | ~0.09 mm² (0.232 → 0.143) | Allowed by the fixed decisions ("small if the engines still fit"); firmware already builds for rv32ec |
| 3 engines instead of 4 | ~0.11 mm² (engine, its FIFOs, one imem read port and config regs) | Owner: changes a fixed decision |
| ISA trims: 48-word imem, one shared CRC, one timestamper | ~0.03–0.06 mm² | Architecting chat |
| Instruction memory in latches (no ISA change) | ~0.02 mm² | RTL chat |

Ibex `micro` alone leaves ~0.70 mm², likely still too full; `micro` plus one of
the others reaches the target.

Measured with Yosys on IHP SG13CMOS5L standard cells (typical corner), before
placement. Die: 8×4 tiles ≈ 1.0 mm²; CMOS5L routes on Metal1–4 plus TopMetal1,
and the first full build already reported routing congestion at ~34 %
utilization.

**Budget: 0.95 mm² of cells + macros (owner, 2026-11-21, for now).** It
replaces the earlier ~0.60 mm² planning ceiling so the full design can go
through layout. Risk: that is ~95 % of the die before routing, far above
the ~34 % at which the first build already reported congestion, so the
layout run will show whether it places and routes. If it does not, the
options below apply.

| Block | Area | Source |
|---|---|---|
| Ibex `small` (RV32IMC) + SoC glue | 0.253 mm² | `syn/ibex/out/soc.stat` |
| SRAM 1024×32 macro (4 KiB; was 512×32, 0.080) | 0.140 mm² | LEF 416.64 × 336.46 µm |
| **Protocol Engine block, after rework** | **0.516 mm²** (was 0.631) | `pe_block` synthesis |
| Total | ~0.91 mm² | within the 0.95 mm² budget; routability unproven |

The plan estimated 2–3k cells per engine. The verified RTL (`src/pe_engine.v`,
lockstep-equal to the golden model) is about 11k cells per engine.

## Where the PE area goes

| Part | Area | Notes |
|---|---|---|
| Engine logic (each) | ~100k µm² | ~15k µm² flops; ~86k µm² combinational: variable shifters for IN/OUT in both directions, pin-window rotators (OUT/SET/MOV and side-set), operand muxes, CRC with variable width, divider resync arithmetic |
| Engine FIFOs (each) | ~21k µm² | TX + RX, 4 × 32 bits each |
| Block, shared | ~199k µm² | 64×16 instruction memory in flops (~50k) with 4 × 64:1 read ports (~45k), 4 × 7 config registers (~44k), pads, flags, register read mux |

## Rework done (no ISA change)

Lockstep-verified (300 seeds × 1000 cycles × 2 program styles, all 115 bins).

| Change | Effect |
|---|---|
| One 64-bit funnel shifter for IN/OUT, one pin-window unit for OUT/SET/MOV, one shared operand mux | engine 121k → 107k µm² |
| 2-deep TX/RX FIFOs (model default, spec and tests updated) | engine 107k → 96k µm² |
| Config registers store only defined bits (unused bits read 0) | −152 flops |
| Instruction memory: one clock gate per word, no enable muxes | −1,024 mux2 |

Block: 0.631 → 0.516 mm² (4 × 96k engines + 130k shared).

Remaining big items per engine, measured by tying config fields to constants:
configurable OUT/SET/side bases −20k µm², IN base −6k, CRC −5k, side-set −5k,
both shift directions −3k, coder/stuffer −3k, WAIT timeout −2k.

## Options (original list; 1–3 are now done)

No-regret (no ISA change; lockstep keeps them safe):

1. **Share one funnel shifter** for all IN/OUT shifting, one window rotator for OUT/SET/MOV, and generate pin masks with comparators instead of rotated masks. Estimated −35 to −45k µm² per engine.
2. **2-deep FIFOs** (the plan's own lever). About −40k µm² total. Changes the FIFO depth parameter only.
3. **Pack the config registers** to their used bits, and keep the instruction memory in latches. About −40k µm².

Estimated result: PE block ≈ 0.35–0.40 mm². That is still ~0.70 mm² in total with Ibex `small`, above the ceiling.

Decisions needed (they change fixed decisions or the ISA):

4. **Ibex `micro`** (RV32EC): −0.11 mm², and an easier 60 MHz slow-corner close.
5. **3 engines** instead of 4: −25 %.
6. **ISA trims:** one shared CRC unit, a single shared timestamper (logic-analyzer mode on one engine), and a 48-word instruction memory.

Recommended order: 1–3 now (measurable, verification-safe), then choose
among 4–6 with real numbers.

# TileLink Notes

Background reference for the TL-UL bridge in `rtl/tilelink_ul_to_axi4lite.sv`
and for SiFive interview context. TileLink is SiFive's chip-to-chip and
on-chip interconnect protocol; every SiFive core (E2, S5, U7, P5, …) speaks
TileLink natively. AXI is bridged at the SoC boundary.

## The three conformance levels

| Level | Name | Channels | What it does |
|---|---|---|---|
| TL-UL | Uncached Lightweight | A, D | Single-beat reads/writes; like AXI4-Lite |
| TL-UH | Uncached Heavyweight | A, D | Adds bursts, atomics, hints |
| TL-C  | Cached | A, B, C, D, E | Adds coherence: probe / release / grant / finish |

Most SiFive Essential / Performance cores expose TL-UL or TL-UH on the
peripheral port and TL-C on the coherent memory port.

## The five channels (TL-C; subset for TL-UL/TL-UH)

Channels flow between a **master** (request initiator) and a **slave**
(responder). Direction depends on channel:

| Ch | Direction | Purpose | Opcodes (subset) |
|----|-----------|---------|------------------|
| A | M → S | Request | Get, PutFullData, PutPartialData, AcquireBlock (TL-C) |
| B | S → M | Probe (TL-C only) | ProbeBlock |
| C | M → S | Probe response / release (TL-C) | ProbeAck, ProbeAckData, Release, ReleaseData |
| D | S → M | Response | AccessAck, AccessAckData, Grant, GrantData |
| E | M → S | Grant acknowledgement (TL-C) | GrantAck |

**TL-UL uses only A and D.** That makes it directly comparable to AXI4-Lite,
which is why the bridge in this repo is the right scope to demonstrate
channel literacy without scaffolding a coherence protocol.

## TL-UL channel A signal set

```
a_valid     M → S    Master asserts when request is presented
a_ready     S → M    Slave asserts when it accepts the request
a_opcode    [2:0]    0=PutFullData  1=PutPartialData  4=Get
a_param     [2:0]    Reserved on TL-UL; always 0
a_size      [z-1:0]  log2(bytes); for 32-bit word, a_size=2 (4 bytes)
a_source    [o-1:0]  Master-assigned txn ID; slave echoes on D
a_address   [a-1:0]  Byte address; must be size-aligned
a_mask      [w-1:0]  Byte enables for Put*; must cover full word for PutFullData
a_data      [8w-1:0] Write data for Put*; ignored for Get
a_corrupt            (TL-UH+) data integrity bit
```

## TL-UL channel D signal set

```
d_valid     S → M    Slave asserts when response is presented
d_ready     M → S    Master asserts when it accepts the response
d_opcode    [2:0]    0=AccessAck (write resp)   1=AccessAckData (read resp)
d_param     [1:0]    Reserved on TL-UL; always 0
d_size      [z-1:0]  Echoed from a_size
d_source    [o-1:0]  Echoed from a_source — master uses to route response
d_sink      [i-1:0]  Slave-assigned (only meaningful for TL-C Grant)
d_denied             Set if slave could not satisfy (analogous to SLVERR)
d_data      [8w-1:0] Read data on AccessAckData; undefined on AccessAck
d_corrupt            (TL-UH+) data integrity bit
```

## Handshake rules (apply to every channel)

1. **Ready-valid:** beat transfers when `valid && ready` both high on a
   rising clock edge. Either can lead.
2. **No combinational dependency:** `ready` may **not** combinationally
   depend on `valid` on the same channel. (Same constraint AXI imposes; both
   protocols learned the lesson from PCI's flow-control deadlocks.)
3. **Persistent valid:** once `valid` asserts, it must stay high with stable
   payload until `ready` accepts. (Same as AXI's VALID/READY rules in §A3.2.1.)

## Source-based ordering — the key TL ↔ AXI difference

AXI orders responses by **transaction ID** (AWID/BID, ARID/RID); same-ID
responses come back in order, different-ID responses may reorder. TileLink
orders by **source**: the master assigns `a_source`, and the slave **must
echo it** in `d_source`. Responses with the same `a_source` come back in
issue order; different sources are unordered.

Practical consequence: TileLink masters route responses by lookup on
`d_source`, not by position in a queue. A bridge from TL to AXI typically
maps `a_source` → `awid/arid` directly.

## TL vs AXI4-Lite at a glance

| Aspect | AXI4-Lite | TileLink TL-UL |
|---|---|---|
| Channels per write | AW + W + B (three) | A + D (two) |
| Channels per read | AR + R (two) | A + D (two) |
| Per-transaction ID | No (single outstanding) | `a_source` / `d_source` |
| Burst | No | No (TL-UH yes) |
| Atomics | No | No (TL-UH yes) |
| Coherence | No | TL-C only |
| Strobes / byte enables | wstrb | a_mask (same semantics) |
| Error response | bresp/rresp[1:0]=SLVERR | d_denied (single bit) |
| Spec owner | Arm | SiFive (open) |

The biggest practical difference: **a write transaction is one beat on one
channel** in TileLink (the request carries address + data + mask together),
versus three handshakes across two channels in AXI4-Lite. The bridge in this
repo serializes that: it cannot start the AXI AW/W handshakes until the TL
A beat has been accepted, and it cannot accept a new A beat until the AXI B
response has returned and been forwarded on D.

## Where TileLink shows up in SiFive cores

- **Front-end fetch port** on E/S/U series — TL-C if there's an L2,
  TL-UL/TL-UH if not.
- **System bus** — TL-UL/UH for peripherals (CLINT, PLIC, debug, UART, SPI).
- **Memory port** — TL-C for coherent paths into L2 / DRAM controller.
- **Periphery converter** — TL-UL/AXI4-Lite bridges (exactly what this repo
  models) are everywhere a third-party IP block sits.

## Coherence (TL-C) in one paragraph

A coherent master that wants exclusive access issues an `AcquireBlock` on A.
The home slave (typically an L2) either grants directly (sends `Grant` on D)
or sends `ProbeBlock` on B to other masters that may hold the line. Those
masters respond on C with `ProbeAck` (clean) or `ProbeAckData` (dirty
writeback). When all probes are answered, the home slave issues `Grant` on
D, and the requester acknowledges on E with `GrantAck`. This is MESI-style
coherence with explicit acknowledgement at every step — the five-channel
structure exists specifically to keep these flows non-overlapping.

## Verification implications (interview talking points)

1. **No reorder buffer in TL-UL slaves.** A bridge from TL-UL to AXI4-Lite
   does not need to track multiple outstanding requests — the spec only
   guarantees per-source ordering, and a single-source bridge can be FIFO.
   Bumping to multi-source means a source-indexed response buffer.

2. **Channel B/C deadlock is the coherence-verification challenge.** A
   master that blocks on D may also need to respond on C; if its C-channel
   buffering depends on D-channel progress, you have a fabric-level
   deadlock. Formal is the right tool — bounded sequence proofs on the
   five-channel state space.

3. **TL formal properties are public.** Diplomacy (the Chisel-side TL
   generator in Rocket / SiFive cores) emits SVA assertions; freedom-from-X
   and ready-valid stability properties ship in the open-source repo.

4. **TLM is well-defined.** TL has a published "TL-Monitor" reference;
   building a UVM monitor for TL is mechanical compared to AXI where
   different vendors interpret optional features differently.

## Spec reference

Free download: <https://www.sifive.com/documentation> → "TileLink
Specification, Version 1.8.1". The diagrams in §3.4 (channel topology)
and §6 (TL-UL operation tables) are the ones interviewers tend to draw on
the whiteboard.

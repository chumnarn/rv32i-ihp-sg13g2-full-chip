# RV32I single-cycle core for IHP SG13G2

This project implements the RV32I core described by the HOLY CORE single-cycle
tutorial and wraps it as an IHP SG13G2 full chip. The chip includes its pad
ring, loader/debug interface, 128-byte instruction memory, 128-byte data
memory, timing constraints, power distribution configuration, and bond pads.

## Implemented ISA

- RV32I `LUI`, `AUIPC`, `JAL`, `JALR`
- All six conditional branches
- `LB`, `LH`, `LW`, `LBU`, `LHU`
- `SB`, `SH`, `SW` with byte enables
- All base integer register/immediate ALU operations
- `FENCE` and `FENCE.I` as no-ops for this single-master core
- Illegal instructions and misaligned control/data accesses raise `trap_o` and
  hold the PC. No trap-vector/CSR machinery is included.

The memory interfaces are zero-wait-state. `data_rdata_i` is the aligned
32-bit word containing `data_addr_o`; the core performs byte-lane selection.

## RTL simulation

The self-checking testbench needs Icarus Verilog:

```sh
mkdir -p build
make sim
```

It exercises arithmetic, register zero, branch, jump, word/byte/halfword
memory accesses, byte enables, and illegal-instruction trapping.

## Full-chip loader interface

Hold `input_PAD[0]` high to reset the CPU and access the memories:

- `input_PAD[1]`: memory select (`0` instruction, `1` data)
- `input_PAD[2]`: write strobe
- `input_PAD[9:3]`: byte address (`0` through `127`)
- `bidir_PAD[7:0]`: byte write/read data

For a write, present address, memory select, and data, assert the write strobe,
then apply a rising edge to `clk_PAD`. Deassert the strobe to read the selected
byte back. After loading the program, drive `input_PAD[0]` low; the CPU leaves
reset and begins at address zero.

`output_PAD[7]` reports a trap, `output_PAD[6]` mirrors loader mode, and
`output_PAD[5:0]` reports `PC[7:2]`. The analog pads are reserved.

## LibreLane / IHP SG13G2

Install LibreLane and the IHP Open PDK, then point `PDK_ROOT` to the directory
that contains `ihp-sg13g2`. The PDK must contain:

```text
ihp-sg13g2/libs.tech/librelane/config.tcl
```

Run:

```sh
make harden
```

This invokes LibreLane's `Chip` flow in manual-PDK mode with
`librelane/config.yaml`. The initial target is 25 MHz (`CLOCK_PERIOD` = 40 ns)
in a 1600 um square die. Tune the die area, density, and clock period from
actual timing/congestion reports for the installed PDK revision.

## Interface notes

- Reset is asynchronous, active low (`rst_ni`).
- Instruction fetch is always active at `instr_addr_o`.
- Data requests assert `data_req_o`; stores also assert `data_we_o`.
- `data_be_o` contains one byte strobe per little-endian byte lane.
- The data-memory system must ignore writes unless both `data_req_o` and
  `data_we_o` are asserted.
- The full-chip wrapper uses IHP pad cells and bond pads. A fabrication release
  still requires successful DRC, LVS, antenna, density, timing, and IR-drop
  signoff for the exact PDK and LibreLane revisions.

  ![openroad](img/rv32i-openroad.png)

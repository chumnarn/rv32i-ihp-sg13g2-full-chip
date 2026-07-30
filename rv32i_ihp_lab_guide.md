# คู่มือ Lab: RV32I Single-Cycle Core บน IHP SG13G2

**Version:** 1.0  
**วันที่อัปเดต:** 30 กรกฎาคม 2026  
**ระยะเวลา:** ประมาณ 2–3 ชั่วโมง  
**ระดับ:** Intermediate (มีพื้นฐาน Verilog/SystemVerilog และ RISC-V)  
**Repository:** https://github.com/chumnarn/rv32i-ihp-sg13g2-full-chip

---

## ภาพรวม Workshop

Lab นี้จะพาคุณผ่านกระบวนการทั้งหมดของโปรเจกต์ **RV32I full-chip** ตั้งแต่ทำความเข้าใจ RTL ไปจนถึงการรัน simulation และ (optionally) การ harden ด้วย LibreLane บน IHP SG13G2 130nm open PDK

หลังจากจบ Lab นี้ คุณจะสามารถ:

- อธิบาย architecture ของ single-cycle RV32I core และ chip wrapper ได้
- รัน self-checking simulation ด้วย Icarus Verilog
- ใช้ loader interface เพื่อโหลดโปรแกรมเข้า on-chip memory
- ปรับแต่งโปรแกรม RISC-V ที่รันบน chip และตรวจสอบผลลัพธ์
- เริ่มต้นกระบวนการ physical synthesis ด้วย LibreLane (ขั้นตอน harden)

---

## Prerequisites

### ความรู้ที่ต้องมี

- เขียนและอ่าน SystemVerilog ได้ระดับ module/always block
- เข้าใจ RISC-V RV32I instruction encoding เบื้องต้น (opcode, funct3, immediate)
- ใช้ command line (Linux/macOS) ได้

### เครื่องมือที่ต้องติดตั้ง

| เครื่องมือ | เวอร์ชันแนะนำ | วัตถุประสงค์ |
|---|---|---|
| [Icarus Verilog](https://steveicarus.github.io/iverilog/) | ≥ 11.0 | RTL simulation |
| [GTKWave](http://gtkwave.sourceforge.net/) | ≥ 3.3 | ดู waveform (optional) |
| Python 3 | ≥ 3.9 | รัน behavioral sim (ถ้าไม่มี iverilog) |
| Git | any | clone repository |
| LibreLane + IHP Open PDK | latest | สำหรับ Lab 4 (harden) เท่านั้น |

### ติดตั้ง Icarus Verilog

**Ubuntu/Debian:**
```bash
sudo apt-get install iverilog gtkwave
```

**macOS (Homebrew):**
```bash
brew install icarus-verilog gtkwave
```

**ตรวจสอบการติดตั้ง:**
```bash
iverilog -V
```

> ✅ **จุดตรวจสอบ:** ต้องเห็นข้อความเวอร์ชัน เช่น `Icarus Verilog version 11.0`

---

## โครงสร้างโปรเจกต์

```
rv32i-ihp-sg13g2-full-chip/
├── rtl/
│   ├── rv32i_core.sv       ← RV32I core (single-cycle)
│   ├── chip_core.sv        ← core + memories + loader interface
│   └── chip_top.sv         ← full chip พร้อม IHP pad ring
├── tb/
│   ├── rv32i_core_tb.sv    ← testbench สำหรับ core
│   └── chip_core_tb.sv     ← testbench สำหรับ chip_core
├── librelane/
│   ├── config.yaml         ← LibreLane flow config
│   ├── chip_top.sdc        ← timing constraints (25 MHz)
│   └── pdn_cfg.tcl         ← power distribution network
├── ip/
│   └── bondpad_70x70_novias/ ← GDS + LEF สำหรับ bond pad
└── Makefile
```

---

## Lab 1: Clone และทำความเข้าใจ RTL

**ระยะเวลา:** 20 นาที  
**Objective:** Clone repository และอ่าน RTL ของ `rv32i_core.sv` เพื่อทำความเข้าใจ datapath

### Instructions

1. Clone repository:
   ```bash
   git clone https://github.com/chumnarn/rv32i-ihp-sg13g2-full-chip.git
   cd rv32i-ihp-sg13g2-full-chip
   ```

2. เปิดไฟล์ `rtl/rv32i_core.sv` ด้วย editor ที่ถนัด แล้วหา module port list:
   ```bash
   head -20 rtl/rv32i_core.sv
   ```
   สังเกต interface หลัก:
   - `instr_addr_o` / `instr_rdata_i` — instruction memory bus
   - `data_req_o`, `data_we_o`, `data_be_o`, `data_addr_o`, `data_wdata_o`, `data_rdata_i` — data memory bus
   - `trap_o` — สัญญาณ illegal instruction หรือ misaligned access

3. ดู decode logic ใน `always @*` block — core นี้เป็น **combinational decode + sequential register file**:
   ```bash
   grep -n "case (opcode)" rtl/rv32i_core.sv
   ```

4. ตรวจสอบ trap logic — PC จะ **hold** และ `trap_o` จะเป็น 1 เมื่อพบ illegal instruction หรือ misaligned address:
   ```bash
   grep -n "trap_o\|illegal\|misaligned" rtl/rv32i_core.sv | head -20
   ```

5. เปิด `rtl/chip_core.sv` แล้วดู loader interface:
   ```bash
   grep -n "load_mode\|load_write\|loader_write" rtl/chip_core.sv | head -15
   ```

> 💡 **เคล็ดลับ:** `chip_core` ใช้ `input_in[0]` (load_mode) เพื่อ hold reset ของ CPU ขณะโหลดโปรแกรม CPU จะไม่รันจนกว่าจะ deassert load_mode

### Expected Result

คุณควรเข้าใจว่า:
- core อ่าน instruction ทุก cycle จาก `instr_addr_o`
- memory request ออกพร้อม instruction (zero-wait-state)
- `data_be_o[3:0]` คือ byte enable สำหรับ store

---

## Lab 2: รัน Core Simulation (rv32i_core_tb)

**ระยะเวลา:** 15 นาที  
**Objective:** Compile และรัน self-checking testbench สำหรับ RV32I core

### Background

`rv32i_core_tb.sv` โหลด machine code ลงใน array จำลอง instruction memory แล้วรัน 15 clock cycle ก่อนตรวจสอบค่าใน register file และ data memory โปรแกรมที่ใช้ทดสอบครอบคลุม: ADD, SUB, SW/LW, BEQ (taken/not-taken), JAL, SB, LBU, LH และ illegal instruction trap

### Instructions

1. ตรวจสอบว่า `build/` directory มีอยู่:
   ```bash
   mkdir -p build
   ```

2. Compile testbench ด้วย Icarus Verilog:
   ```bash
   iverilog -g2012 -Wall -s rv32i_core_tb \
     -o build/rv32i_core_tb.vvp \
     rtl/rv32i_core.sv tb/rv32i_core_tb.sv
   ```

   หรือใช้ Makefile:
   ```bash
   make sim
   ```

3. รัน simulation:
   ```bash
   vvp build/rv32i_core_tb.vvp
   ```

### Expected Result

```
PASS: RV32I core regression
```

> ⚠️ **คำเตือน:** ถ้าเห็น `FAIL:` ตามด้วยชื่อ test และค่า pc — หมายความว่า register file หรือ memory มีค่าผิด ให้ดูที่ขั้นตอน Troubleshooting ด้านล่าง

### Troubleshooting

| ปัญหา | วิธีแก้ |
|---|---|
| `iverilog: command not found` | ติดตั้ง iverilog ตาม Prerequisites |
| `syntax error` ขณะ compile | ตรวจสอบว่าใช้ flag `-g2012` เพื่อเปิด SystemVerilog support |
| `FAIL: JAL link` | ตรวจสอบ `imm_j` decode ใน `rv32i_core.sv` บรรทัดที่มี `imm_j` |
| `FAIL: byte strobes` | ตรวจสอบ `data_be_o` ใน STORE case ของ `always @*` |

---

## Lab 3: รัน Full-Chip Simulation (chip_core_tb)

**ระยะเวลา:** 20 นาที  
**Objective:** ทดสอบ loader interface และการรันโปรแกรมผ่าน chip_core

### Background

`chip_core_tb.sv` จำลองการทำงานของ loader — เขียนโปรแกรมเข้า instruction memory ทีละ byte ผ่าน pad interface ก่อนปล่อยให้ CPU รัน เหมือนกับการโปรแกรมชิปจริงบน PCB

โปรแกรมที่โหลด:
```asm
addi x1, x0, 5      # x1 = 5
addi x2, x0, 7      # x2 = 7
add  x3, x1, x2     # x3 = 12
sw   x3, 0(x0)      # mem[0] = 12
jal  x0, 0          # infinite loop (halt)
```

### Instructions

1. Compile chip_core testbench:
   ```bash
   iverilog -g2012 -Wall -s chip_core_tb \
     -o build/chip_core_tb.vvp \
     rtl/rv32i_core.sv rtl/chip_core.sv tb/chip_core_tb.sv
   ```

   หรือใช้ Makefile:
   ```bash
   make sim-chip
   ```

2. รัน simulation:
   ```bash
   vvp build/chip_core_tb.vvp
   ```

### Expected Result

```
PASS: full-chip loader/run regression
```

> ✅ **จุดตรวจสอบ:** simulation ตรวจสอบสองสิ่ง — `dmem[0] == 12` และ `output_out[7] == 0` (ไม่มี trap)

### Troubleshooting

| ปัญหา | วิธีแก้ |
|---|---|
| `FAIL: unexpected trap` | ตรวจสอบว่า `load_mode` ถูก deassert ก่อน CPU เริ่มรัน |
| `FAIL: dmem[0]=0x00000000` | loader อาจเขียน byte ผิด address — ดู `loader_write_byte` task ใน testbench |
| compile error: `analog` net | เพิ่ม `-g2012` flag; `tri` net ต้องการ SystemVerilog mode |

---

## Lab 4: เขียนและทดสอบโปรแกรมของคุณเอง

**ระยะเวลา:** 30 นาที  
**Objective:** แก้ไข testbench เพื่อโหลดโปรแกรม RV32I ของคุณเองและตรวจสอบผล

### Background

RV32I instruction encoding ที่ใช้บ่อย:

| Instruction | Encoding (hex) | คำอธิบาย |
|---|---|---|
| `addi rd, rs1, imm` | ขึ้นอยู่กับ operand | rd = rs1 + imm |
| `add rd, rs1, rs2` | ขึ้นอยู่กับ operand | rd = rs1 + rs2 |
| `sw rs2, imm(rs1)` | — | mem[rs1+imm] = rs2 |
| `lw rd, imm(rs1)` | — | rd = mem[rs1+imm] |
| `jal x0, 0` | `0x0000006f` | infinite loop (halt) |

> 💡 **เคล็ดลับ:** ใช้ [RISC-V assembler online](https://luplab.gitlab.io/rvcodecjs/) เพื่อแปลง assembly เป็น hex ได้เลย

### Instructions

1. คัดลอก testbench เพื่อแก้ไข:
   ```bash
   cp tb/chip_core_tb.sv tb/my_program_tb.sv
   ```

2. เปิด `tb/my_program_tb.sv` แล้วแก้ไข section `loader_write_word` ให้โหลดโปรแกรมของคุณ เช่น — คำนวณ Fibonacci:
   ```systemverilog
   loader_write_word(7'd0,  32'h00100093); // addi x1, x0, 1   (F0=1)
   loader_write_word(7'd4,  32'h00100113); // addi x2, x0, 1   (F1=1)
   loader_write_word(7'd8,  32'h002081b3); // add  x3, x1, x2  (F2=2)
   loader_write_word(7'd12, 32'h00310133); // add  x2, x2, x3  (F3=3) -- ต่อเนื่อง...
   loader_write_word(7'd16, 32'h00302023); // sw   x3, 0(x0)
   loader_write_word(7'd20, 32'h0000006f); // jal  x0, 0
   ```

3. แก้ไข check condition ตามผลที่คาดหวัง:
   ```systemverilog
   if (dut.data_memory[0] !== 32'd2) begin   // ← เปลี่ยนค่าตามโปรแกรมของคุณ
       $display("FAIL: dmem[0]=%08x", dut.data_memory[0]);
       $fatal(1);
   end
   ```

4. เพิ่ม `repeat` cycle ถ้าโปรแกรมยาวขึ้น (เพิ่มจาก 7 เป็น 15 หรือมากกว่า):
   ```systemverilog
   repeat (15) @(posedge clk);
   ```

5. Compile และรัน:
   ```bash
   iverilog -g2012 -Wall -s my_program_tb \
     -o build/my_program_tb.vvp \
     rtl/rv32i_core.sv rtl/chip_core.sv tb/my_program_tb.sv
   vvp build/my_program_tb.vvp
   ```

> ⚠️ **คำเตือน:** instruction memory มี 32 words (128 bytes) เท่านั้น อย่าเขียนโปรแกรมเกิน address `0x7C` (word index 31)

### Expected Result

```
PASS: full-chip loader/run regression
```

พร้อมค่าใน `dmem[0]` ที่ตรงกับผลที่โปรแกรมของคุณควรให้

---

## Lab 5: ดู Waveform ด้วย GTKWave (optional)

**ระยะเวลา:** 15 นาที  
**Objective:** เพิ่ม VCD dump เข้าไปใน testbench แล้วดู signal บน GTKWave

### Instructions

1. แก้ไข `tb/rv32i_core_tb.sv` — เพิ่ม VCD dump ต่อจากบรรทัด `initial begin`:
   ```systemverilog
   initial begin
       $dumpfile("build/rv32i_core_tb.vcd");
       $dumpvars(0, rv32i_core_tb);
       // ... ส่วนที่เหลือเหมือนเดิม
   ```

2. Compile และรัน simulation ใหม่:
   ```bash
   make sim
   ```

3. เปิด GTKWave:
   ```bash
   gtkwave build/rv32i_core_tb.vcd &
   ```

4. ใน GTKWave:
   - ขยาย `rv32i_core_tb` > `dut` ใน Signal panel ซ้ายมือ
   - Drag สัญญาณเหล่านี้ลงมาใน waveform area:
     - `clk`, `rst_n`
     - `pc_o`
     - `instr_addr_o`, `instr_rdata_i`
     - `data_req_o`, `data_we_o`, `data_addr_o`, `data_wdata_o`
     - `trap_o`
   - กด **Ctrl+Shift+F** (Fit) เพื่อดู waveform ทั้งหมด

> 💡 **เคล็ดลับ:** เปลี่ยน radix เป็น Hexadecimal ด้วยการคลิกขวาที่ signal name แล้วเลือก **Data Format > Hex**

### Expected Result

คุณจะเห็น PC เพิ่มขึ้นทีละ 4 ทุก cycle จนกระทั่ง instruction ที่ 14 (illegal) แล้ว PC หยุดและ `trap_o` ขึ้นเป็น 1

---

## Lab 6: Harden ด้วย LibreLane (สำหรับผู้ที่มี PDK)

**ระยะเวลา:** 1–2 ชั่วโมง (ส่วนใหญ่เป็นเวลารอ EDA tools)  
**Objective:** รัน LibreLane Chip flow เพื่อสร้าง GDS layout จาก RTL

> 📝 **หมายเหตุ:** Lab นี้ต้องการ LibreLane และ IHP Open PDK ติดตั้งไว้แล้ว ถ้ายังไม่มีสามารถข้ามไปได้

### Prerequisites สำหรับ Lab นี้

- LibreLane ติดตั้งแล้ว (ดูที่ [LibreLane docs](https://librelane.readthedocs.io))
- IHP Open PDK clone แล้วที่ path ใดก็ได้ และ set `PDK_ROOT`:
  ```bash
  export PDK_ROOT=/path/to/pdk   # ต้องมี ihp-sg13g2/ อยู่ใน directory นี้
  ```

### Instructions

1. ตรวจสอบว่า `PDK_ROOT` set ถูกต้อง:
   ```bash
   ls $PDK_ROOT/ihp-sg13g2/libs.tech/librelane/config.tcl
   ```

   > ✅ **จุดตรวจสอบ:** ต้องเห็นไฟล์ `config.tcl` — ถ้าไม่เห็นแสดงว่า PDK path ผิด

2. รัน LibreLane Chip flow:
   ```bash
   make harden
   ```

   คำสั่งนี้เรียก:
   ```bash
   librelane librelane/config.yaml \
     --pdk ihp-sg13g2 \
     --pdk-root "$PDK_ROOT" \
     --manual-pdk \
     --save-views-to final/
   ```

3. ติดตาม progress ใน terminal — flow จะผ่านขั้นตอน: Synthesis → Floorplan → Placement → CTS → Routing → DRC → LVS

4. เมื่อเสร็จ ดู timing report:
   ```bash
   find librelane/runs -name "*.rpt" | xargs grep -l "WNS" | head -5
   ```

5. เปิด layout ด้วย KLayout (ถ้ามี):
   ```bash
   make klayout
   ```

   หรือดูใน OpenROAD GUI:
   ```bash
   make openroad
   ```

> ⚠️ **คำเตือน:** ถ้า timing fail (WNS < 0) ให้เพิ่ม `CLOCK_PERIOD` ใน `librelane/config.yaml` จาก 40 ns เป็น 50 ns แล้วรัน `make harden` ใหม่

### Key Parameters ใน librelane/config.yaml

| Parameter | ค่าเริ่มต้น | คำอธิบาย |
|---|---|---|
| `CLOCK_PERIOD` | 40 ns (25 MHz) | ลดเพื่อเพิ่ม target frequency |
| `DIE_AREA` | 1600 × 1600 µm | ขนาด die — เพิ่มถ้า routing congested |
| `TARGET_DENSITY` | (ดูใน config) | ความหนาแน่นของ cell placement |

### Expected Result

```
[INFO]: Flow complete.
```

พร้อมไฟล์ GDS, LEF, และ timing/power report บันทึกที่ `final/`

---

## สรุปและ Key Takeaways

- **Single-cycle RV32I** มี datapath ง่าย — decode, execute, memory, writeback เกิดขึ้นใน clock เดียว ทำให้ง่ายต่อการ verify แต่ frequency ต่ำกว่า pipelined core
- **Loader interface** ใช้ 3 input pad (load_mode, mem_select, write_strobe) + 7-bit address + 8-bit data ช่วยให้โปรแกรม chip ได้โดยไม่ต้องใช้ JTAG
- **trap_o** hold PC ไว้เมื่อพบ illegal instruction — ไม่มี CSR/trap-vector ใน design นี้ ต้องใช้ output pad ตรวจสอบสถานะ
- **byte enable (`data_be_o`)** สำคัญมากสำหรับ SB/SH — memory system ต้องเขียนเฉพาะ byte ที่ enable เท่านั้น
- **LibreLane + IHP SG13G2** เป็น open-source flow ทั้งหมด ตั้งแต่ RTL จนถึง GDS สามารถส่ง fabricate ได้จริง

---

## Next Steps

- เพิ่ม CSR registers (mstatus, mepc, mtvec) เพื่อรองรับ trap handler
- เพิ่ม pipeline stages (IF/ID/EX/MEM/WB) เพื่อเพิ่ม frequency
- ขยาย memory จาก 128 bytes เป็น 4 KB โดยเพิ่ม `MEM_WORDS` parameter
- ลอง implement M-extension (MUL/DIV) และเพิ่ม testcase
- อ่านเพิ่มเติม: [RISC-V Spec](https://riscv.org/technical/specifications/) | [LibreLane Docs](https://librelane.readthedocs.io) | [IHP Open PDK](https://github.com/IHP-GmbH/IHP-Open-PDK)

---

## Appendix A: RISC-V Instruction Quick Reference

### R-Type (register-register)

```
[funct7 7b][rs2 5b][rs1 5b][funct3 3b][rd 5b][opcode 7b]
opcode = 0110011
```

| Instruction | funct7 | funct3 |
|---|---|---|
| ADD | 0000000 | 000 |
| SUB | 0100000 | 000 |
| SLL | 0000000 | 001 |
| XOR | 0000000 | 100 |
| SRL | 0000000 | 101 |
| SRA | 0100000 | 101 |
| OR  | 0000000 | 110 |
| AND | 0000000 | 111 |

### I-Type (immediate)

```
[imm[11:0] 12b][rs1 5b][funct3 3b][rd 5b][opcode 7b]
opcode ADDI/SLTI/... = 0010011
opcode LOAD          = 0000011
opcode JALR          = 1100111
```

### Loader Interface Pin Map

| Pin | Direction | คำอธิบาย |
|---|---|---|
| `input_PAD[0]` | input | load_mode — 1 = hold CPU reset, เปิด loader |
| `input_PAD[1]` | input | mem_select — 0 = IMEM, 1 = DMEM |
| `input_PAD[2]` | input | write_strobe — rising edge = write |
| `input_PAD[9:3]` | input | byte_address [6:0] (0–127) |
| `bidir_PAD[7:0]` | bidir | write data (host→chip) / read data (chip→host) |
| `output_PAD[7]` | output | trap status |
| `output_PAD[6]` | output | load_mode mirror |
| `output_PAD[5:0]` | output | PC[7:2] word index |

---

## Appendix B: Makefile Targets

| Target | คำสั่ง | คำอธิบาย |
|---|---|---|
| `make sim` | iverilog + vvp | รัน rv32i_core_tb |
| `make sim-chip` | iverilog + vvp | รัน chip_core_tb |
| `make lint` | verilator --lint-only | ตรวจ lint warnings |
| `make harden` | librelane | รัน full physical synthesis |
| `make harden-nodrc` | librelane (skip DRC) | harden แบบข้าม DRC/antenna check |
| `make openroad` | librelane | เปิด OpenROAD GUI จาก last run |
| `make klayout` | librelane | เปิด KLayout จาก last run |
| `make clean` | rm -r | ลบ build/, runs/, final/ |

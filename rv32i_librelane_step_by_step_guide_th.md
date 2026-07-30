# คู่มือ Step-by-Step: RV32I Full-Chip Implementation ด้วย LibreLane และ IHP SG13G2

> Repository: [chumnarn/rv32i-ihp-sg13g2-full-chip](https://github.com/chumnarn/rv32i-ihp-sg13g2-full-chip)  
> Revision ที่ใช้ตรวจสอบคู่มือนี้: `d8bd4df53c439b900a74be3c94ebc917df7eb3f1`  
> Top-level design: `chip_top`  
> Flow: LibreLane `Chip`  
> PDK: `ihp-sg13g2`  
> Standard-cell library: `sg13g2_stdcell`  
> Target clock: 25 MHz (`CLOCK_PERIOD = 40 ns`)

คู่มือนี้อธิบายตั้งแต่ตรวจสอบ RTL จนถึง GDSII สำหรับชิป RV32I แบบ full-chip ซึ่งรวม CPU core, instruction/data memory, loader/debug interface, I/O pad ring, power pads, analog pads, core power ring และ bond pads

---

## 1. เป้าหมายและขอบเขต

เมื่อทำตามคู่มือนี้ ผู้ใช้ควรสามารถ:

1. เตรียม LibreLane และ IHP SG13G2 PDK
2. ตรวจสอบ RTL ด้วย lint และ self-checking simulation
3. เข้าใจโครงสร้าง CPU, memory และ loader interface
4. ตรวจสอบ timing constraints, die/core area, pad order และ PDN
5. รัน LibreLane `Chip` flow จาก RTL ถึง GDSII
6. เปิดผลลัพธ์ด้วย OpenROAD และ KLayout
7. อ่าน timing, area, routing, DRC, LVS และ antenna reports
8. แยกแยะระหว่างผลที่ใช้ debug กับผลที่พร้อมสำหรับ signoff

> **สำคัญ:** คำว่า “flow completed” ไม่ได้หมายความว่า chip พร้อมผลิต ต้องตรวจ timing, DRC, LVS, antenna, density, power integrity และ package/bonding plan สำหรับ PDK revision ที่จะใช้จริง

---

## 2. ภาพรวมสถาปัตยกรรม

```mermaid
flowchart TB
    PAD["IHP SG13G2 pad ring"] --> WRAP["chip_top"]
    WRAP --> CORE["chip_core"]
    CORE --> CPU["rv32i_core"]
    CORE --> IMEM["Instruction memory<br/>32 × 32 bits"]
    CORE --> DMEM["Data memory<br/>32 × 32 bits"]
    HOST["External loader/debug host"] --> PAD
```

### 2.1 ไฟล์หลัก

| ไฟล์ | หน้าที่ |
|---|---|
| `rtl/rv32i_core.sv` | RV32I single-cycle CPU |
| `rtl/chip_core.sv` | CPU, instruction memory, data memory และ loader interface |
| `rtl/chip_top.sv` | Full-chip wrapper และ IHP I/O pad cells |
| `tb/rv32i_core_tb.sv` | Self-checking CPU regression |
| `tb/chip_core_tb.sv` | ทดสอบ loader และการรันโปรแกรม |
| `librelane/config.yaml` | LibreLane `Chip` flow configuration |
| `librelane/chip_top.sdc` | Clock และ I/O timing constraints |
| `librelane/pdn_cfg.tcl` | Core PDN grid/ring |
| `ip/bondpad_70x70_novias/` | GDS/LEF ของ bond pad |
| `Makefile` | คำสั่ง simulation, lint, hardening และเปิด GUI |

### 2.2 RV32I ที่รองรับ

- `LUI`, `AUIPC`, `JAL`, `JALR`
- Conditional branch ทั้ง 6 แบบ
- `LB`, `LH`, `LW`, `LBU`, `LHU`
- `SB`, `SH`, `SW` พร้อม byte enable
- Base integer register/immediate ALU operations
- `FENCE` และ `FENCE.I` เป็น no-op
- Illegal instruction และ misaligned control/data access ทำให้ `trap_o` เป็น 1 และ PC หยุด

ไม่มี CSR, interrupt controller, trap vector หรือ privileged architecture

### 2.3 หน่วยความจำ

`chip_core` มี memory แบบ RTL array:

| Memory | Organization | Capacity |
|---|---:|---:|
| Instruction memory | 32 words × 32 bits | 128 bytes |
| Data memory | 32 words × 32 bits | 128 bytes |

หน่วยความจำทั้งสองไม่ได้ instantiate SRAM macro จึงมีแนวโน้มถูกสังเคราะห์เป็น standard cells เช่น flip-flops, muxes และ combinational decoding ขนาดพื้นที่และ timing จึงต่างจากการใช้ compiled SRAM อย่างมาก

---

## 3. Full-Chip I/O และ Loader Protocol

### 3.1 จำนวน pad

ชิปใช้ pad ทั้งหมด 40 pads:

| กลุ่ม | จำนวน | ตำแหน่ง |
|---|---:|---|
| Clock + reset | 2 | South |
| Bidirectional data | 8 | South |
| Analog/reserved | 8 | East |
| Core power `VDD`, `VSS` | 2 | East |
| Digital output | 8 | North |
| I/O power `IOVDD`, `IOVSS` | 2 | North |
| Digital input | 10 | West |

### 3.2 Loader interface

ขณะโหลดโปรแกรม ให้กำหนด `input_PAD[0] = 1` เพื่อ hold CPU in reset และเปิด loader:

| Signal | หน้าที่ |
|---|---|
| `input_PAD[0]` | Load mode; `1` = reset CPU และเข้า loader |
| `input_PAD[1]` | Memory select; `0` = instruction, `1` = data |
| `input_PAD[2]` | Write strobe |
| `input_PAD[9:3]` | Byte address `0–127` |
| `bidir_PAD[7:0]` | Byte write/read data |

ขั้นตอนเขียน 1 byte:

1. กำหนด `input_PAD[0] = 1`
2. เลือก instruction/data memory ด้วย `input_PAD[1]`
3. กำหนด byte address ที่ `input_PAD[9:3]`
4. ขับข้อมูล 8-bit เข้าที่ `bidir_PAD[7:0]`
5. กำหนด `input_PAD[2] = 1`
6. สร้าง rising edge ที่ `clk_PAD`
7. ลด `input_PAD[2] = 0`

Instruction 32-bit ต้องเขียนแบบ little-endian ทีละ 4 bytes

### 3.3 Status outputs

| Output | ความหมาย |
|---|---|
| `output_PAD[7]` | Trap status |
| `output_PAD[6]` | Load-mode mirror |
| `output_PAD[5:0]` | `PC[7:2]` หรือ word index |

`analog_PAD[7:0]` ถูก reserve ไว้สำหรับ mixed-signal peripherals ในอนาคต

---

## 4. เตรียมเครื่อง

ตัวอย่างนี้เหมาะกับ Ubuntu 24.04 หรือ WSL2 Ubuntu โดยใช้ LibreLane ผ่าน Nix ซึ่งเป็นวิธีที่เอกสาร LibreLane แนะนำ

กำหนด workspace กลางหนึ่งครั้ง:

```bash
mkdir -p "${PWD}/rv32i-work"
export RV32I_WORK_ROOT="${PWD}/rv32i-work"
```

### 4.1 ติดตั้งเครื่องมือพื้นฐาน

```bash
sudo apt update
sudo apt install -y git make curl xz-utils
```

สำหรับ RTL simulation/lint นอก Nix shell:

```bash
sudo apt install -y iverilog verilator
```

ตรวจสอบ:

```bash
git --version
make --version
iverilog -V
verilator --version
```

### 4.2 ติดตั้ง Nix

ติดตั้งตามเอกสาร LibreLane/Nix ที่เป็นปัจจุบัน จากนั้นเปิด terminal ใหม่และตรวจ:

```bash
nix --version
```

### 4.3 ติดตั้ง LibreLane

```bash
mkdir -p "${RV32I_WORK_ROOT}/eda"
cd "${RV32I_WORK_ROOT}/eda"
git clone https://github.com/librelane/librelane.git
cd librelane
nix-shell
```

ภายใน Nix shell:

```bash
librelane --version
librelane --smoke-test
yosys -V
openroad -version
klayout -v
```

ควรบันทึก LibreLane commit และ tool versions ทุกครั้งที่สร้างผลสำหรับเปรียบเทียบหรือ signoff:

```bash
git rev-parse HEAD
librelane --version
yosys -V
openroad -version
klayout -v
```

---

## 5. ติดตั้ง IHP SG13G2 PDK

### 5.1 Clone PDK

เลือก directory สำหรับ PDK โดยไม่วางทับ LibreLane repository:

```bash
mkdir -p "${RV32I_WORK_ROOT}/pdk"
cd "${RV32I_WORK_ROOT}/pdk"
git clone --recursive https://github.com/IHP-GmbH/IHP-Open-PDK.git
```

Repository ของ IHP มี directory `ihp-sg13g2` อยู่ภายใน ดังนั้นกำหนด `PDK_ROOT` เป็น root ของ repository:

```bash
export PDK_ROOT="${RV32I_WORK_ROOT}/pdk/IHP-Open-PDK"
```

ตรวจไฟล์ที่ LibreLane ต้องใช้:

```bash
test -f "${PDK_ROOT}/ihp-sg13g2/libs.tech/librelane/config.tcl"
test -f "${PDK_ROOT}/ihp-sg13g2/libs.tech/librelane/sg13g2_stdcell/config.tcl"
```

ถ้าทั้งสองคำสั่งคืนค่า exit code 0 แสดงว่า path ถูกต้อง

### 5.2 บันทึก PDK revision

```bash
git -C "${PDK_ROOT}" rev-parse HEAD
git -C "${PDK_ROOT}" status --short
```

ควรใช้ PDK revision เดิมตลอดการทดลองหนึ่งชุด การเปลี่ยน PDK commit อาจทำให้ LEF, Liberty, DRC/LVS deck และผล timing เปลี่ยน

### 5.3 PDK smoke test

```bash
PDK_ROOT="${PDK_ROOT}" \
PDK=ihp-sg13g2 \
librelane --manual-pdk --smoke-test
```

ถ้า smoke test แจ้งว่าขาด `FILL_CELL`, `DECAP_CELL`, `WELLTAP_CELL` หรือ `ENDCAP_CELL` แสดงว่า LibreLane กับ PDK revision ไม่เข้ากัน ควรเลือก revision pair ที่ผ่านการทดสอบร่วมกัน แทนการแก้ PDK config แบบสุ่ม

---

## 6. Clone และตรวจ repository

```bash
mkdir -p "${RV32I_WORK_ROOT}/designs"
cd "${RV32I_WORK_ROOT}/designs"
git clone https://github.com/chumnarn/rv32i-ihp-sg13g2-full-chip.git
cd rv32i-ihp-sg13g2-full-chip
```

ตรวจ revision:

```bash
git log -1 --oneline
git status --short
```

ตรวจโครงสร้าง:

```bash
find . -maxdepth 3 -type f | sort
```

ตรวจไฟล์สำคัญ:

```bash
sed -n '1,260p' librelane/config.yaml
sed -n '1,260p' librelane/chip_top.sdc
sed -n '1,320p' librelane/pdn_cfg.tcl
```

---

## 7. RTL Verification ก่อน Physical Design

อย่าเริ่ม hardening ถ้า simulation และ lint ยังไม่ผ่าน เพราะ physical implementation ไม่ได้พิสูจน์ functional correctness

### 7.1 CPU regression

```bash
make sim
```

ผลสำเร็จ:

```text
PASS: RV32I core regression
```

Testbench ตรวจ arithmetic, x0, branch, jump, word/byte/halfword access, byte enables และ illegal-instruction trap

### 7.2 Loader/full-chip core regression

```bash
make sim-chip
```

ผลสำเร็จ:

```text
PASS: full-chip loader/run regression
```

Testbench โหลดโปรแกรมเข้า instruction memory ทีละ byte แล้วปล่อย CPU ให้คำนวณ `5 + 7` และเขียน `12` ลง data memory

### 7.3 Lint

```bash
make lint
```

ตรวจ warning อย่างน้อย:

- Width mismatch
- Implicit net
- Undriven/unused signal
- Incomplete combinational assignment
- Latch inference
- Multiple drivers
- Unsupported synthesis construct

`--Wno-fatal` ทำให้ warning ไม่หยุด flow ดังนั้นต้องอ่าน warning เอง:

```bash
verilator --lint-only --Wall --Wno-fatal \
  rtl/rv32i_core.sv rtl/chip_core.sv 2>&1 | tee build/verilator-lint.log
```

> `make lint` ยังไม่ lint `chip_top.sv` เพราะไฟล์นี้ instantiate IHP pad cells การ lint top-level ต้องเพิ่ม Verilog models ของ I/O cells จาก PDK หรือทำผ่าน LibreLane ซึ่งรู้ PDK model paths

---

## 8. ทำความเข้าใจ `config.yaml`

### 8.1 Flow และ design

```yaml
meta:
  version: 3
  flow: Chip

DESIGN_NAME: chip_top
PDK: ihp-sg13g2
STD_CELL_LIBRARY: sg13g2_stdcell
```

`Chip` flow ต่างจาก `Classic` ตรงที่รองรับ top-level I/O pads, pad placement, bond pads และ full-chip assembly

### 8.2 RTL input

```yaml
VERILOG_FILES:
  - dir::../rtl/rv32i_core.sv
  - dir::../rtl/chip_core.sv
  - dir::../rtl/chip_top.sv
VERILOG_DEFINES: [FUNCTIONAL]
```

ลำดับไฟล์ช่วยให้ module definitions พร้อมก่อน top-level elaboration ส่วน `FUNCTIONAL` ใช้เลือก behavioral/functional definitions ที่ PDK models รองรับ

### 8.3 Die และ core area

```yaml
FP_SIZING: absolute
DIE_AREA: [0, 0, 1600, 1600]
CORE_AREA: [365, 365, 1235, 1235]
PL_TARGET_DENSITY_PCT: 35
```

ค่าพื้นฐาน:

- Die: `1600 × 1600 µm`
- Die area: `2.56 mm²`
- Core width/height: `870 × 870 µm`
- Core area: `0.7569 mm²`
- Placement target density: `35%`

พื้นที่ระหว่าง die boundary กับ core ใช้สำหรับ I/O pads, bond pads, pad routing, seal/edge clearance และ core power ring

### 8.4 Clock

```yaml
CLOCK_PORT: clk_PAD
CLOCK_NET: clk_pad/p2c
CLOCK_PERIOD: 40
```

ความถี่:

$$f = \frac{1}{T} = \frac{1}{40\ \text{ns}} = 25\ \text{MHz}$$

Clock ถูกสร้างที่ internal output pin `clk_pad/p2c` ของ input pad cell ไม่ใช่ที่ package pad โดยตรง วิธีนี้แยก core clock tree จาก path ภายใน input pad

### 8.5 Power nets และ PDN

```yaml
VDD_NETS: [VDD]
GND_NETS: [VSS]
PDN_CORE_RING: true
PDN_CORE_RING_CONNECT_TO_PADS: true
PDN_CFG: dir::pdn_cfg.tcl
```

PDN script สร้าง:

1. Core voltage domain
2. Vertical stripes
3. Horizontal stripes
4. Via connections ระหว่าง stripe layers
5. Standard-cell rails
6. Core ring
7. Connection จาก core ring ไป power pads

Ring width ถูกตั้งไว้ 15 µm ทั้งแนวตั้งและแนวนอน

> ต้องตรวจว่า `VDD/VSS` และ `IOVDD/IOVSS` เชื่อมครบตาม PDK global-connect rules และผล LVS อย่าพิจารณาเฉพาะภาพ layout

### 8.6 Bond pads

```yaml
PAD_BONDPAD_NAME: bondpad_70x70_novias
EXTRA_GDS:
  - dir::../ip/bondpad_70x70_novias/gds/bondpad_70x70_novias.gds
EXTRA_LEFS:
  - dir::../ip/bondpad_70x70_novias/lef/bondpad_70x70_novias.lef
```

- LEF ให้ abstract geometry และ pin/obstruction information แก่ P&R
- GDS ให้ geometry จริงสำหรับ stream-out
- ชื่อ macro ใน LEF/GDS ต้องตรงกับ `PAD_BONDPAD_NAME`

ตรวจชื่อ macro:

```bash
grep -n '^MACRO ' ip/bondpad_70x70_novias/lef/bondpad_70x70_novias.lef
```

### 8.7 DRC/overlap checker substitution

Configuration มี:

```yaml
substituting_steps:
  Checker.IllegalOverlap: null
```

นี่คือการนำ `Checker.IllegalOverlap` ออกจาก flow ไม่ใช่การพิสูจน์ว่าไม่มี illegal overlap ต้องตรวจ overlap และ DRC ด้วย signoff tools ที่เหลือ โดยเฉพาะบริเวณ I/O pad กับ bond pad

---

## 9. ตรวจ Timing Constraints

ไฟล์ `librelane/chip_top.sdc`:

1. สร้าง clock ที่ `clk_pad/p2c`
2. กำหนด input delay ให้ `rst_n_PAD`, `input_PAD[*]`, `bidir_PAD[*]`
3. กำหนด output delay ให้ `output_PAD[*]`, `bidir_PAD[*]`
4. กำหนด output load
5. กำหนด clock uncertainty และ transition
6. ใช้ propagated clock

ตรวจ SDC path:

```yaml
PNR_SDC_FILE: dir::chip_top.sdc
SIGNOFF_SDC_FILE: dir::chip_top.sdc
FALLBACK_SDC: dir::chip_top.sdc
```

ตรวจ clock net instance/pin กับ RTL:

```bash
grep -n 'sg13g2_IOPadIn clk_pad' rtl/chip_top.sv
grep -n 'CLOCK_' librelane/config.yaml
```

หลัง synthesis/floorplan ให้ตรวจ log ว่า:

- `clk_pad/p2c` ถูก resolve ได้จริง
- มี clock เพียงตัวที่ต้องการ
- ไม่มี unconstrained sequential endpoints
- ไม่มี ignored timing paths ที่ไม่ได้ตั้งใจ

---

## 10. Preflight ก่อนรันเต็ม

ภายใน LibreLane Nix shell:

```bash
export PDK_ROOT="/absolute/path/to/IHP-Open-PDK"
cd /absolute/path/to/rv32i-ihp-sg13g2-full-chip
```

ตรวจ environment:

```bash
test -d "${PDK_ROOT}/ihp-sg13g2"
test -f "${PDK_ROOT}/ihp-sg13g2/libs.tech/librelane/config.tcl"
command -v librelane
command -v yosys
command -v openroad
command -v klayout
```

ตรวจ config parsing/available options:

```bash
librelane --help
```

เก็บ provenance:

```bash
mkdir -p build
{
  date --iso-8601=seconds
  git rev-parse HEAD
  git -C "${PDK_ROOT}" rev-parse HEAD
  librelane --version
  yosys -V
  openroad -version
  klayout -v
} | tee build/tool-revisions.txt
```

---

## 11. รัน Full RTL-to-GDSII

### 11.1 คำสั่งหลัก

```bash
make harden
```

Make target ขยายเป็น:

```bash
librelane librelane/config.yaml \
  --pdk ihp-sg13g2 \
  --pdk-root "${PDK_ROOT}" \
  --manual-pdk \
  --save-views-to final/
```

LibreLane จะสร้าง run directory ใต้:

```text
librelane/runs/RUN_<date>_<time>/
```

ดู log แบบ real time:

```bash
find librelane/runs -maxdepth 2 -name info.log -print
```

### 11.2 ลำดับ implementation โดยแนวคิด

```mermaid
flowchart TB
    A["RTL lint/elaboration"] --> B["Synthesis + mapping"]
    B --> C["Pad placement + floorplan"]
    C --> D["PDN + placement"]
    D --> E["CTS + routing"]
    E --> F["RC extraction + STA"]
    F --> G["DRC + LVS + antenna"]
    G --> H["GDSII + final reports"]
```

ขั้นสำคัญที่ควรตรวจ:

1. **Lint/elaboration** — modules, pad cells และ widths ถูกต้อง
2. **Synthesis** — ไม่มี unmapped cells หรือลูป combinational
3. **Floorplan/pad placement** — pad order, orientation, core clearance
4. **PDN** — rings, stripes, rails, pad connections
5. **Placement** — density, legality, congestion
6. **CTS** — clock buffers, skew, insertion delay, max slew/cap
7. **Global routing** — congestion/overflow
8. **Detailed routing** — route DRC
9. **RC extraction/STA** — setup/hold ทุก signoff corner
10. **Physical verification** — DRC, LVS, antenna, density
11. **Stream-out** — final GDS includes standard cells, pads และ bond pads

### 11.3 Debug run โดยข้าม signoff checks

```bash
make harden-nodrc
```

คำสั่งนี้ข้าม:

- `KLayout.DRC`
- `Magic.DRC`
- `KLayout.Antenna`
- `KLayout.Density`

ใช้สำหรับทดสอบว่า flow ไปถึงปลายทางได้หรือเปิด layout เท่านั้น ห้ามใช้ผลนี้อ้างว่า DRC-clean, antenna-clean, density-clean หรือ tapeout-ready

---

## 12. ตรวจผลลัพธ์

หา run ล่าสุด:

```bash
RUN_DIR="$(
  find librelane/runs -mindepth 1 -maxdepth 1 -type d \
    -printf '%T@ %p\n' |
  sort -nr |
  head -n 1 |
  cut -d' ' -f2-
)"
printf '%s\n' "${RUN_DIR}"
```

### 12.1 Logs

```bash
sed -n '1,240p' "${RUN_DIR}/error.log"
sed -n '1,240p' "${RUN_DIR}/warning.log"
sed -n '1,240p' "${RUN_DIR}/info.log"
```

ค้นหาประเด็นสำคัญ:

```bash
grep -RniE \
  'error|fatal|unmapped|unconstrained|violation|overflow|antenna|drc|lvs|setup|hold|max slew|max cap' \
  "${RUN_DIR}" |
  tee build/run-important-messages.txt
```

### 12.2 Final views

```bash
find "${RUN_DIR}/final" -maxdepth 3 -type f | sort
find final -maxdepth 3 -type f | sort
```

ไฟล์ที่คาดหวังขึ้นกับ LibreLane version แต่โดยทั่วไปควรมี:

- GDSII
- DEF
- gate-level Verilog/netlist
- SDC
- SPEF
- SDF
- metrics JSON/CSV
- signoff reports

### 12.3 Resolved configuration

```bash
python3 -m json.tool "${RUN_DIR}/resolved.json" \
  > build/resolved.pretty.json
```

ตรวจค่าที่ LibreLane ใช้จริง ไม่ใช่เฉพาะค่าที่เขียนใน YAML:

```bash
grep -nE \
  '"(DESIGN_NAME|PDK|STD_CELL_LIBRARY|CLOCK_PERIOD|DIE_AREA|CORE_AREA|PL_TARGET_DENSITY_PCT)"' \
  build/resolved.pretty.json
```

---

## 13. เปิด Layout

### 13.1 OpenROAD

```bash
make openroad
```

ใช้ตรวจ:

- Floorplan และ core boundary
- Standard-cell placement
- Clock tree
- PDN
- Routing congestion
- Routed nets
- Timing paths

![OpenRoad](img/rv32i-openroad.png)


### 13.2 KLayout

```bash
make klayout
```

ใช้ตรวจ:

- Pad ring และ pad orientation
- Bond-pad alignment
- Hierarchy
- GDS layers
- Core-to-pad routing
- Power/ground geometry
- DRC marker database ถ้ามี

![Klayout](img/rv32i-klayout.png)

ถ้า GUI เปิดไม่ได้ใน WSL2 ให้ตรวจ WSLg/display environment ก่อน อย่ารันใหม่ทั้ง flow เพราะผล GDS/DEF อาจสร้างสำเร็จแล้ว

---

## 14. ตรวจ Metrics

ค้นหา metrics files:

```bash
find "${RUN_DIR}" -type f \
  \( -name 'metrics.json' -o -name 'metrics.csv' \) \
  -print
```

แสดง metrics ที่เกี่ยวกับ area/timing/routing/signoff:

```bash
METRICS_JSON="$(find "${RUN_DIR}" -type f -name metrics.json | tail -n 1)"

python3 - "${METRICS_JSON}" <<'PY'
import json
import re
import sys

path = sys.argv[1]
data = json.load(open(path, encoding="utf-8"))
pattern = re.compile(
    r"area|instance|cell|wire|length|slack|wns|tns|"
    r"route|overflow|drc|antenna|lvs|density|power",
    re.IGNORECASE,
)
for key in sorted(data):
    if pattern.search(key):
        print(f"{key}: {data[key]}")
PY
```

เนื่องจากชื่อ metric อาจเปลี่ยนตาม LibreLane/METRICS version ให้ค้นจาก key จริงแทนการสมมติชื่อ

### 14.1 Checklist metrics

| รายการ | เกณฑ์เบื้องต้น |
|---|---|
| Die/core area | ตรงกับ config/resolved config |
| Instance count | ไม่มีการเพิ่มผิดปกติจาก unmapped/inferred logic |
| Placement utilization | ไม่สูงจนเกิด congestion |
| Global routing overflow | 0 สำหรับผลที่ต้องการ signoff |
| Detailed routing DRC | 0 |
| Setup WNS | ≥ 0 ns ทุก signoff corner |
| Hold WNS | ≥ 0 ns ทุก signoff corner |
| TNS | 0 ns |
| Max slew/cap/fanout | ไม่มี violation |
| Antenna | 0 หรือมี waiver ที่อนุมัติ |
| LVS | Match/pass |
| KLayout/Magic DRC | 0 หรือมี waiver ที่อนุมัติ |
| Density | Pass |

---

## 15. Timing Analysis และ Timing Closure

ค้น STA reports:

```bash
find "${RUN_DIR}" -type f \
  \( -iname '*summary*.rpt' -o -iname '*checks*.rpt' \
     -o -iname '*max*.rpt' -o -iname '*min*.rpt' \) \
  | sort
```

ค้น setup/hold violations:

```bash
grep -RniE \
  'slack.*VIOLATED|setup.*violation|hold.*violation|negative slack' \
  "${RUN_DIR}" |
  tee build/timing-violations.txt
```

### 15.1 ถ้า setup ไม่ผ่าน

วิเคราะห์ตามลำดับ:

1. ยืนยันว่า clock period และ I/O delay ถูกต้อง
2. ตรวจว่า path เป็น core path หรือ pad I/O path
3. ดู logic depth และ high-fanout nets
4. ตรวจ max slew/max capacitance ก่อน
5. ลด congestion หรือ placement density
6. ปรับ synthesis/placement optimization
7. ถ้า specification ยอมรับ ให้เพิ่ม `CLOCK_PERIOD`

ตัวอย่างลดเป้าหมายจาก 25 MHz เป็น 20 MHz:

```yaml
CLOCK_PERIOD: 50
```

$$f = \frac{1}{50\ \text{ns}} = 20\ \text{MHz}$$

### 15.2 ถ้า hold ไม่ผ่าน

- ตรวจ min corner ที่ fail
- ตรวจ clock skew และ short data paths
- ตรวจว่า hold repair step ทำงาน
- อย่าแก้ด้วยการเพิ่ม clock period เพราะ hold โดยทั่วไปไม่ขึ้นกับ period แบบเดียวกับ setup

### 15.3 ถ้ามี max slew/capacitance

- ตรวจ net และ driver cell
- ตรวจ fanout
- ตรวจ buffer insertion
- ตรวจ pad load และ `OUTPUT_CAP_LOAD`
- ตรวจว่าปัญหาเกิดเฉพาะ slow corner หรือทุก corner

---

## 16. Routing และ Congestion

ค้น routing reports:

```bash
find "${RUN_DIR}" -type f | grep -Ei \
  'globalrouting|detailedrouting|route|congestion|drc'
```

ค้น overflow:

```bash
grep -RniE 'overflow|congestion' "${RUN_DIR}" \
  | tee build/routing-congestion.txt
```

Configuration มี:

```yaml
GRT_ALLOW_CONGESTION: true
```

ค่านี้อนุญาตให้ flow เดินหน้าต่อเมื่อ global routing พบ congestion แต่ไม่ได้ทำให้ congestion หาย ก่อน signoff ต้องยืนยันว่า detailed routing จบและ route DRC เป็นศูนย์

ถ้า congestion สูง:

1. ตรวจ congestion map
2. ลด `PL_TARGET_DENSITY_PCT`
3. เพิ่ม core area
4. ปรับ pad/pin placement
5. ตรวจ high-fanout nets และ memory mux structure
6. พิจารณาแทน inferred memories ด้วย SRAM macros

---

## 17. Physical Verification

### 17.1 DRC

```bash
find "${RUN_DIR}" -type f | grep -Ei 'drc|klayout|magic'
grep -RniE 'drc.*(error|violation|count)|violations?' "${RUN_DIR}"
```

ตรวจ marker ใน KLayout และแยก:

- Core routing violations
- Pad/bond-pad overlaps
- Metal width/spacing/enclosure
- Via enclosure/cut class
- Density
- Seal/die-edge related issues

### 17.2 LVS

```bash
find "${RUN_DIR}" -type f | grep -Ei 'lvs|netgen'
grep -RniE 'lvs|netlists match|mismatch|property errors' "${RUN_DIR}"
```

LVS ต้องตรวจ:

- Top-level port equivalence
- `VDD`, `VSS`, `IOVDD`, `IOVSS`
- I/O pad cells
- Standard-cell instances
- Bond-pad handling
- Shorts/opens
- Unmatched devices/nets

### 17.3 Antenna

```bash
find "${RUN_DIR}" -type f | grep -Ei 'antenna'
grep -RniE 'antenna.*(violation|error|count)' "${RUN_DIR}"
```

ถ้ามี violation ให้ดู net, metal segment และ gate pin ที่ได้รับผล จากนั้นใช้ diode/jumper/routing repair ที่ PDK รองรับ

### 17.4 Power integrity

แม้ flow ผ่าน DRC/LVS ควรตรวจเพิ่ม:

- Core ring เชื่อมถึง `VDD/VSS` pads
- Standard-cell rails เชื่อมกับ stripes
- Via arrays ระหว่าง PDN layers
- Pad current capability
- IR drop
- Electromigration
- I/O supply isolation และ return path

---

## 18. ตรวจ GDSII ก่อนส่งต่อ

หา GDS:

```bash
find final "${RUN_DIR}" -type f \
  \( -iname '*.gds' -o -iname '*.gdsii' \) \
  -print
```

Checklist ใน KLayout:

- Die size 1600 × 1600 µm
- Pad ring ครบ 40 pads
- Pad order ตรงกับ `PAD_NORTH/EAST/SOUTH/WEST`
- Bond pad ครบและไม่อยู่นอก die
- Core ring ครบรอบ
- Core routing ไม่ชน pad keepout
- Clock/reset pads อยู่ตำแหน่งที่ package plan ต้องการ
- Power/ground pads สอดคล้อง package pinout
- ไม่มี missing GDS cell/reference
- ไม่มี unexpected empty cell

สร้าง checksum สำหรับ release:

```bash
GDS_FILE="$(find final "${RUN_DIR}" -type f -iname '*.gds' | tail -n 1)"
sha256sum "${GDS_FILE}" | tee build/gds.sha256
```

---

## 19. ทำความสะอาดและรันใหม่

```bash
make clean
```

คำสั่งนี้ลบ:

- `build/`
- `librelane/runs/`
- `final/`

ก่อนใช้ต้องสำรอง run ที่ต้องการเก็บ เพราะเป็นการลบผล implementation ทั้งหมดของ repository working copy

แนวทางที่ปลอดภัยกว่าคือย้ายเฉพาะ run ที่ผ่านการตรวจไป directory สำหรับ archive ก่อน:

```bash
mkdir -p archive
cp -a "${RUN_DIR}" archive/
cp -a build/tool-revisions.txt archive/
```

---

## 20. Troubleshooting

### 20.1 `librelane: command not found`

สาเหตุ: ยังไม่ได้เข้า LibreLane Nix shell

```bash
cd /absolute/path/to/librelane
nix-shell
librelane --version
```

### 20.2 หา PDK ไม่พบ

ตรวจ:

```bash
printf '%s\n' "${PDK_ROOT}"
ls "${PDK_ROOT}/ihp-sg13g2/libs.tech/librelane"
```

`PDK_ROOT` ต้องเป็น directory ที่มี child ชื่อ `ihp-sg13g2`

### 20.3 PDK configuration variables ขาด

ถ้าพบ `FILL_CELL`, `DECAP_CELL`, `WELLTAP_CELL`, `ENDCAP_CELL` missing:

- บันทึก LibreLane/PDK commits
- ตรวจ PDK `config.tcl`
- เลือก revision pair ที่เข้ากัน
- อย่าแก้ชื่อ variable โดยไม่ตรวจ release notes และ PDK library definitions

### 20.4 Pad cell module missing

ตัวอย่าง:

```text
Module sg13g2_IOPadIn not found
```

ตรวจ:

- `PDK=ihp-sg13g2`
- `STD_CELL_LIBRARY=sg13g2_stdcell`
- `--manual-pdk`
- I/O cell Verilog models ใน PDK
- `VERILOG_DEFINES: [FUNCTIONAL]`

### 20.5 Clock pin หาไม่พบ

ถ้า `clk_pad/p2c` ไม่ถูก resolve:

1. ตรวจ instance name ใน `chip_top.sv`
2. ตรวจ pin name ใน I/O cell LEF/Liberty
3. ตรวจ synthesized hierarchy
4. ตรวจว่า synthesis ไม่ flatten/rename ในแบบที่ SDC ไม่รองรับ

### 20.6 Setup violations

- เปิด max path report
- แยก core path กับ I/O path
- ตรวจ slew/capacitance
- ตรวจ congestion
- ลด frequency หรือ optimize logic/placement

### 20.7 Global routing overflow

`GRT_ALLOW_CONGESTION: true` ทำให้ flow อาจเดินต่อได้ ให้ลด density หรือเพิ่ม core area แล้วรันใหม่

### 20.8 KLayout `_tkinter` หรือ GUI error

ปัญหา GUI ไม่จำเป็นต้องหมายความว่า GDS generation fail:

1. ตรวจ step log ก่อน
2. ตรวจว่ามี final GDS หรือไม่
3. เปิด GDS ด้วย KLayout installation ภายนอก environment ได้
4. ใน WSL2 ตรวจ WSLg/display support

### 20.9 DRC ผ่านแต่ LVS ไม่ผ่าน

DRC ตรวจ geometry ส่วน LVS ตรวจ connectivity/device equivalence จึงผ่านอย่างหนึ่งและตกอีกอย่างได้ ให้ตรวจ power nets, pad-cell models, opens/shorts และ top-level ports

---

## 21. Optimization Experiments

เก็บ baseline ก่อนเปลี่ยนค่า:

```bash
cp librelane/config.yaml build/config-baseline.yaml
cp -a "${RUN_DIR}/final" build/final-baseline
```

ทดลองทีละตัวแปร:

| Experiment | ตัวแปร |
|---|---|
| ลด congestion | ลด `PL_TARGET_DENSITY_PCT` |
| เพิ่ม routing space | เพิ่ม `CORE_AREA` |
| ลด setup pressure | เพิ่ม `CLOCK_PERIOD` |
| ปรับ package/pad order | `PAD_NORTH/EAST/SOUTH/WEST` |
| ปรับ PDN | ring/stripe width, pitch, spacing |
| ลด standard-cell memory overhead | ใช้ SRAM macro |

ทุก experiment ควรเก็บ:

- Config
- RTL commit
- LibreLane commit/version
- PDK commit
- Metrics
- Timing summary
- DRC/LVS/antenna summary
- GDS checksum

---

## 22. Final Signoff Checklist

### Functional

- [ ] `make sim` ผ่าน
- [ ] `make sim-chip` ผ่าน
- [ ] Lint reviewed
- [ ] Loader protocol verified
- [ ] RV32I compliance/extended verification ตามเป้าหมายโครงการ

### Configuration

- [ ] RTL/LibreLane/PDK revisions ถูกบันทึก
- [ ] `resolved.json` ถูกเก็บ
- [ ] Clock และ I/O constraints reviewed
- [ ] Pad order ตรงกับ package/bonding plan

### Physical implementation

- [ ] Placement legal
- [ ] Global routing overflow = 0
- [ ] Detailed routing DRC = 0
- [ ] Clock tree ผ่าน skew/slew/cap checks
- [ ] Setup ผ่านทุก corner
- [ ] Hold ผ่านทุก corner
- [ ] Max slew/cap/fanout ผ่าน

### Physical verification

- [ ] KLayout DRC ผ่าน
- [ ] Magic DRC ผ่านหรือ discrepancies ได้รับการอธิบาย
- [ ] LVS match
- [ ] Antenna ผ่าน
- [ ] Density ผ่าน
- [ ] Power connectivity reviewed
- [ ] IR-drop/EM reviewed

### Release

- [ ] GDS hierarchy inspected
- [ ] Bond pads ครบ
- [ ] Power pads/package pins verified
- [ ] Final netlist, SDC, SPEF/SDF และ reports archived
- [ ] GDS checksum recorded
- [ ] ไม่มี checker ถูก skip ใน signoff run

---

## 23. ชุดคำสั่งย่อ

```bash
# เข้า LibreLane environment
cd /absolute/path/to/librelane
nix-shell

# กำหนด PDK
export PDK_ROOT="/absolute/path/to/IHP-Open-PDK"

# เข้า project
cd /absolute/path/to/rv32i-ihp-sg13g2-full-chip

# RTL verification
make sim
make sim-chip
make lint

# Full RTL-to-GDSII
make harden

# เปิดผล
make openroad
make klayout

# Run ล่าสุด
RUN_DIR="$(
  find librelane/runs -mindepth 1 -maxdepth 1 -type d \
    -printf '%T@ %p\n' |
  sort -nr |
  head -n 1 |
  cut -d' ' -f2-
)"

# Errors/warnings
sed -n '1,240p' "${RUN_DIR}/error.log"
sed -n '1,240p' "${RUN_DIR}/warning.log"

# Reports/views
find "${RUN_DIR}/final" -maxdepth 3 -type f | sort
find "${RUN_DIR}" -type f | grep -Ei \
  'timing|summary|route|congestion|drc|lvs|antenna|metrics'
```

---

## 24. เอกสารอ้างอิง

- [RV32I IHP SG13G2 full-chip repository](https://github.com/chumnarn/rv32i-ihp-sg13g2-full-chip)
- [LibreLane Documentation](https://librelane.readthedocs.io/)
- [LibreLane installation on Ubuntu/Other Linux](https://librelane.readthedocs.io/en/latest/installation/nix_installation/installation_linux.html)
- [LibreLane migration/usage guide](https://librelane.readthedocs.io/en/latest/getting_started/migrants/)
- [LibreLane universal flow variables](https://librelane.readthedocs.io/en/latest/reference/common_flow_vars.html)
- [IHP Open Source PDK](https://github.com/IHP-GmbH/IHP-Open-PDK)

---

## สรุป

โปรเจกต์นี้เป็น full-chip RV32I ที่พร้อมใช้เป็นพื้นฐานการเรียนรู้ LibreLane `Chip` flow เพราะครอบคลุมมากกว่า RTL-to-GDS ของ core ทั่วไป ได้แก่ I/O pad ring, loader, power pads, PDN, bond pads และ physical verification

เส้นทางที่ถูกต้องคือ:

1. ทำ functional verification ให้ผ่าน
2. ยืนยัน LibreLane/PDK compatibility
3. ตรวจ constraints และ pad plan
4. รัน `make harden`
5. วิเคราะห์ reports ทุก stage
6. แก้ timing/congestion/physical violations
7. รัน signoff โดยไม่ skip checker
8. ตรวจ GDS, package mapping และเก็บ reproducibility data

ผล `make harden-nodrc` เหมาะกับ debug เท่านั้น ส่วนผลที่จะถือว่า signoff ต้องไม่มี deferred error, ไม่มี skipped signoff checker และต้องผ่านเกณฑ์ใน Final Signoff Checklist ทั้งหมด

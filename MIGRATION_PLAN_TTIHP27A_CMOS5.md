# Migration Plan: Mini MOSbius (`ttsky25b` / `sky130A`) → Tiny Tapeout IHP 27a (`ttihp27a` / `ihp-sg13cmos5l`)

> **Status:** Planning document only — **do not implement during planning**. Intended as a complete, self-contained execution blueprint for Hydrogen.  
> **Source Baseline:** `chatelao/ttsky25b-minimosbius` (commit `6c675e9`, targeting `sky130A` on `ttsky25b`, `3x2` tiles, `uses_3v3: true`, 6 analog pins).  
> **Target Platform:** Tiny Tapeout IHP 27a (`ttihp27a`) on **IHP SG13CMOS5L** (`ihp-sg13cmos5l`, pinned PDK commit `89d42ee6d2fd9b50b86a1aada6fee6673c3e6008`), **`2x2` tiles**, `uses_vapwr: true`, 6 analog pins.

---

## 1. Executive Summary & Critical Architectural Delta

Migrating Mini MOSbius from SkyWater `sky130A` (`ttsky25b`) to IHP `ihp-sg13cmos5l` (`ttihp27a`) is **not** a mechanical layer/symbol swap. Five foundational process and shuttle differences force targeted circuit, switch, and floorplan redesigns before layout begins:

### 1.1 Top 5 Showstoppers / Must-Know Constraints

1. **No Deep N-Well (`nBuLay` is removed and forbidden in SG13CMOS5L)**
   - In `ttsky25b`, `mag/tt_um_mosbius.mag` uses `dnwell` so that NMOS input pairs and programmable NMOS devices (`ota_n`, `diff_n`, `nmos_prog`) tie their local P-well bulk to `itail` / `Vs` to eliminate body effect.
   - In `ihp-sg13cmos5l`, `nBuLay` (`32/0`) is **explicitly removed and forbidden** by the foundry DRC deck (`ihp-sg13cmos5l.drc`: `# nBuLay (32/0) is not allowed in CMOS5L designs`) and rejected by Tiny Tapeout precheck (`valid_layers_ihp_sg13cmos5l` in `tt-support-tools/precheck/tech_data.py` excludes `nBuLay`).
   - **Required action:** Every NMOS bulk in `ota_n`, `diff_n`, and `nmos_prog` **must** connect to global P-substrate (`VGND`). Re-verify `ota_n` and `diff_n` input common-mode range (ICMR) and `nmos_prog` stacked/source-follower behavior with body effect included. PMOS devices (`diff_p`, `pmos_prog`) may still use isolated N-wells (`B = itail` / `Vs`), subject to the `NW.b1 = 1.8 µm` different-potential N-well spacing rule.

2. **Stock `tt-multiplexer` `ihp-sg13cmos5l/tt_asw_3v3` CANNOT be reused verbatim**
   - `TinyTapeout/tt-multiplexer` (`dev-ihp-sg13cmos5l` branch) ships `asw/ihp-sg13cmos5l/tt_asw_3v3`, designed by Sylvain Munaut for chip-level analog pad muxing. Two properties make it unsuitable for direct instantiation as MOSbius's 197 internal crossbar switches:
     - **Functional hazard:** It contains an extra discharge transistor `M3` (`sg13_hv_nmos`, `W=14.58 µm`, `L=0.45 µm`) that **shorts `mod` to `VGND` whenever `ctrl = 0` (OFF)**. In MOSbius's crossbar, multiple switches share each `xpt_*` node and `bus_*` line—every OFF switch would short the shared analog node to ground.
     - **Area impossibility:** Its transmission gate (`M1` PMOS `W=375.44 µm, ng=19`, `M2` NMOS `W=131.22 µm, ng=9`) makes the cell `22.56 µm × 28.50 µm = 642.96 µm²`. Multiplying by 197 instances gives `126,663 µm²`, which is **99.9% of the entire `2x2` tile area (`126,801 µm²`)**, leaving zero space for the shift register, analog blocks, or routing.
   - **Required action:** Create a dedicated compact crossbar switch cell **`mosbius_asw_3v3`** that **reuses Sylvain's verified `1.2V → 3.3V` level shifter (`lv2hv.sch`)**, **removes `M3`**, and pairs it with a right-sized HV transmission gate targeting ~100–200 Ω $R_{on}$ (matching Sky130's 180 µm / 60 µm switch) in a compact footprint (~`14.88 µm × 20–22 µm`).

3. **Tile Footprint Shifts from `3x2` Landscape to `2x2` Near-Square (`tt_analog_2x2_pgvaa.def`)**
   - `TinyTapeout/tt-support-tools/tech/ihp-sg13cmos5l/def/analog/` only provides **`1x2`** (`186.72 × 313.74 µm`) and **`2x2`** (`404.16 × 313.74 µm`) templates for `pgvaa` (`uses_vapwr: true`). There is **no `3x2` analog template** for `ihp-sg13cmos5l`.
   - A `2x2` `pgvaa` slot on SG13CMOS5L (`404.160 × 313.740 µm = 126,801 µm²`) actually offers **+13.9% more total area** than Sky130's `3x2` slot (`493.120 × 225.760 µm = 111,327 µm²`) at lower tile cost (4 tiles vs. 6 tiles).
   - **However, the aspect ratio changes substantially:** width shrinks by **-88.96 µm** (`493.12 → 404.16 µm`), while height grows by **+87.98 µm** (`225.76 → 313.74 µm`). The Sky130 26-column array (`26 × 18.86 µm = 490.36 µm`) cannot fit horizontally without re-pitching to `≤ 14.88 µm` per column (1 DFF wide × 8 rows tall) or folding into fewer, taller columns.

4. **Digital Core Voltage (`VDPWR`) Drops from `1.8 V` to `1.2 V`**
   - On Sky130A, `VDPWR = 1.8 V` and `VAPWR = 3.3 V`.
   - On IHP SG13CMOS5L (`ttihp27a`), `sg13cmos5l_stdcell` is characterized at **`VDPWR = 1.2 V`** (`nom_typ_1p20V_25C`; LV FETs and `tt_pg_1v5_*` power gates are rated up to 1.5 V), while `VAPWR = 3.3 V` (`tt_pg_3v3_2`).
   - A `1.2 V → 3.3 V` level shifter has much tighter overdrive on HV NMOS pull-downs ($V_{th} \approx 0.7\text{ V}$, leaving only ~0.5 V nominal overdrive and ~0.3 V at slow/low-V corners). Using Sylvain's `lv2hv` contention-reduction topology (cross-coupled HV PMOS `M5/M6` with series helper PMOS `M13/M14`) and simulating it across all PVT corners (`1.08 V` to `1.5 V` `VDPWR`, `3.0 V` to `3.6 V` `VAPWR`, `-40 °C` to `125 °C`) is mandatory.

5. **Precheck, Metal Stack, and PDK Tooling Changes**
   - **Metal stack:** SG13CMOS5L has 4 thin metals (`Metal1`–`Metal4`) + 1 thick top metal (`TopMetal1`). **`TopMetal1` (`126/0, 126/1, 126/2`) is strictly forbidden** (reserved for TT's chip-level power grid). All routing, pins, and vertical power stripes share **`Metal1`–`Metal4`** (no `li1` local interconnect layer as in Sky130).
   - **Power stripe rules:** `VDPWR`, `VGND`, and `VAPWR` vertical stripes on `Metal4` must be **≥ `2.1 µm` wide** (up from `1.2 µm` on Sky130; `2.4 µm` recommended), starting at `y ≤ 10 µm` and ending at `y ≥ 303.74 µm`.
   - **Signoff DRC:** CI precheck runs **KLayout SG13CMOS5L DRC** (`ihp-sg13cmos5l.drc`), **not** Magic DRC. Magic (`≥ 8.3.657`) can still be used for interactive layout, extraction, and GDS/LEF export, while KLayout is authoritative for DRC and secondary LVS. Beware of known SG13CMOS5L KLayout PyCell issues (IHP-Open-PDK #1267: missing gate contact, narrow S/D Metal1 on wide devices).

---

### 1.2 Platform Comparison Matrix (`sky130A` vs. `ihp-sg13cmos5l`)

| Parameter | Current (`ttsky25b` / `sky130A`) | Target (`ttihp27a` / `ihp-sg13cmos5l`) |
|---|---|---|
| **Shuttle Action Tag** | `TinyTapeout/tt-gds-action/*@ttsky25b` | `TinyTapeout/tt-gds-action/*@ttihp27a` |
| **PDK Name & Pinned Commit** | `sky130A` | `ihp-sg13cmos5l` @ `89d42ee6d2fd9b50b86a1aada6fee6673c3e6008` |
| **Tile Selection (`info.yaml`)** | `tiles: "3x2"`, `uses_3v3: true`, `analog_pins: 6` | `tiles: "2x2"`, `uses_vapwr: true`, `analog_pins: 6` |
| **Template DEF** | `tt_block_3x2_pgvdd_pgvaa_ana.def` | `tech/ihp-sg13cmos5l/def/analog/tt_analog_2x2_pgvaa.def` |
| **Die Area (`W × H`)** | `493.120 × 225.760 µm` (`111,327 µm²`) | `404.160 × 313.740 µm` (`126,801 µm²`, +13.9%) |
| **Supply Rails** | `VDPWR = 1.8 V`, `VAPWR = 3.3 V`, `VGND = 0 V` | `VDPWR = 1.2 V` (nom, up to 1.5 V), `VAPWR = 3.3 V`, `VGND = 0 V` |
| **Compact MOSFET Model** | BSIM4 (`sky130_fd_pr__*`) | PSP 103.6 via OSDI (`sg13_lv_*`, `sg13_hv_*`) |
| **HV Analog Devices** | `nfet_g5v0d10v5` / `pfet_g5v0d10v5` ($L_{\min}=0.5\ \mu\text{m}$) | `sg13_hv_nmos` ($L_{\min}=0.45\ \mu\text{m}$) / `sg13_hv_pmos` ($L_{\min}=0.40\ \mu\text{m}$) |
| **LV Digital Devices** | `nfet_01v8` / `pfet_01v8_hvt` ($L_{\min}=0.15\ \mu\text{m}$) | `sg13_lv_nmos` / `sg13_lv_pmos` ($L_{\min}=0.13\ \mu\text{m}$) |
| **Isolated NMOS (Deep N-Well)** | Available (`dnwell`) — used in `ota_n`, `diff_n`, `nmos_prog` | **NOT AVAILABLE** (`nBuLay` 32/0 forbidden) — tie NMOS bulk to `VGND` |
| **Standard Cell Library** | `sky130_fd_sc_hd` (height `2.72 µm`, tapless, 4 power pins) | `sg13cmos5l_stdcell` (height `3.78 µm`, **built-in taps**, 2 power pins `VDD`/`VSS`) |
| **Usable Metal Layers** | `li1`, `met1`–`met4` (`met5` forbidden) | `Metal1`–`Metal4` (`TopMetal1` forbidden; no `li1`) |
| **Pin Layer (Digital & Analog)** | `met4` (analog width `0.9 µm`, digital `0.3 µm`) | `Metal4` (analog width `3.0 µm`, digital `0.3 µm`) |
| **Power Stripes Layer & Min Width** | `met4`, min width `1.2 µm`, `y ≤ 10` to `y ≥ H-10` | `Metal4`, min width **`2.1 µm`** (`2.4 µm` rec.), `y ≤ 10` to `y ≥ 303.74 µm` |
| **Boundary Marker Layer** | `prBoundary.boundary` (`235/4`) | `prBoundary.boundary` (`189/4`) |
| **CI Signoff DRC** | Magic DRC + KLayout FEOL/BEOL/special | **KLayout SG13CMOS5L DRC** (`ihp-sg13cmos5l.drc`) |
| **GitHub Actions Runner** | `ubuntu-24.04`, `actions/checkout@v4` | `ubuntu-26.04`, `actions/checkout@v7` |

---

## 2. Current Project Inventory & Pre-Existing Issues to Resolve

### 2.1 Circuit Hierarchy & Device Inventory (`ttsky25b-minimosbius`)

From `xschem/simulation/tt_um_mosbius.spice` and `mag/tt_um_mosbius_lvs.out`:

- **Top-level (`tt_um_mosbius`)**:
  - **Digital control interface**: `clk`, `ui_in[0]` (`dat_in`), `ui_in[1]` (`enable`), `ui_in[2]` (`rst_n`), `uo_out[0]` (`dat_out`). Note: the module's top-level `rst_n` pin is unused; reset is fed through `ui_in[2]`.
  - **Analog interface**: `ua[0..4]` (`bus1..bus5`), `ua[5]` (`ibias`, nominal `100 µA` sink into chip). `ua[6..7]` unused.
  - **Shift register (`shift_reg`)**: **196 bits** arranged in **26 columns** (`16 × shift_reg_len8` + `8 × shift_reg_len7` + `2 × shift_reg_len6`):
    - `196 × sky130_fd_sc_hd__dfrtp_1` (D-FF with active-low async reset)
    - `196 × sky130_fd_sc_hd__and2_1` (gates each FF output with `enable`)
    - `26 × sky130_fd_sc_hd__clkinv_1` (1 local clock inverter per column)
    - `1 × sky130_fd_sc_hd__clkinv_16` (global clock inverter driving `clkb` to all 26 columns)
    - `~290 × sky130_fd_sc_hd__tap_1` (substrate/well taps required by Sky130 tapless HD cells)
  - **Crossbar & control switches**: **197 × `tt_asw_3v3`** total:
    - 196 switches paired 1:1 with shift register bits (grouped inside `16 × mosbius_col8`, `8 × mosbius_col7`, `2 × mosbius_col6`) covering: 6 internal A/B buses, 6 bus A/B short switches, 5 external pin switches (`bus1..bus5`), all analog block terminal-to-bus switches, and internal programmability switches.
    - 1 standalone `tt_asw_3v3` (`tt_asw_3v3_0`) in `ota_n` driven by the complement of `ctrl_diode` via 1 standalone LV inverter (`nfet_01v8` `W=0.42/L=0.15` + `pfet_01v8_hvt` `W=1.0/L=0.15`).
  - **Analog core blocks (10 blocks, all HV `g5v0d10v5` FETs)**:

| Block (Instances) | Active Devices (Sky130 `g5v0d10v5`) | Dummy Devices | Internal Switches | Sky130 Bulk Connection |
|---|---|---|---|---|
| `mirror_n` (×1) | 6× NMOS `W=10/L=1, nf=2` (ref, fixed, `i1_base`, `i1_1x`, `i2_base`, `i2_1x`); 2× NMOS `W=20/L=1, nf=4` (`i1_2x`, `i2_2x`) | 1× NMOS `W=20/L=1, nf=4` | 4× `tt_asw_3v3` | `GND` |
| `mirror_p` (×1) | 5× PMOS `W=30/L=1, nf=6` (ref, `i1_base`, `i1_1x`, `i2_base`, `i2_1x`); 2× PMOS `W=60/L=1, nf=12` (`i1_2x`, `i2_2x`) | 1× PMOS `W=40/L=1, nf=8`; 1× PMOS `W=5/L=1, nf=1` | 4× `tt_asw_3v3` | `VAPWR` |
| `ota_n` (×1) | 2× PMOS load `W=60/L=1, nf=12`; 2× NMOS diff pair `W=40/L=0.5, nf=8`; 2× NMOS tail `W=20/L=1, nf=4` + 1× `W=40/L=1, nf=8`; 1× LV inv | 1× PMOS `W=20/L=1, nf=4`; 1× NMOS `W=10/L=0.5, nf=2` | 4× `tt_asw_3v3` (2 tail + 2 diode mux) | **Diff pair NMOS bulk = `itail` (DNWELL!)** |
| `diff_n` (×1) | 2× NMOS diff pair `W=40/L=0.5, nf=8`; 2× NMOS tail `W=20/L=1, nf=4` + 1× `W=40/L=1, nf=8` | 1× NMOS `W=10/L=0.5, nf=2` | 3× `tt_asw_3v3` (2 tail + 1 source-to-GND) | **Diff pair NMOS bulk = `itail` (DNWELL!)** |
| `diff_p` (×1) | 2× PMOS diff pair `W=120/L=0.5, nf=24`; 2× PMOS tail `W=60/L=1, nf=12` + 1× `W=120/L=1, nf=24` | 1× PMOS `W=20/L=0.5, nf=4` | 3× `tt_asw_3v3` (2 tail + 1 source-to-VAPWR) | Diff pair PMOS bulk = `itail` (iso N-well) |
| `nmos_prog` (×2: `nfeta`, `nfetb`) | 2× NMOS `W=10/L=0.5, nf=2` (base + 1x); 1× NMOS `W=20/L=0.5, nf=4` (2x) | 1× NMOS `W=20/L=0.5, nf=4` | 3× `tt_asw_3v3` (2 width + 1 source-to-GND) | **All NMOS bulk = `Vs` (DNWELL!)** |
| `pmos_prog` (×2: `pfeta`, `pfetb`) | 2× PMOS `W=30/L=0.5, nf=6` (base + 1x); 1× PMOS `W=60/L=0.5, nf=12` (2x) | 1× PMOS `W=20/L=0.5, nf=4` | 3× `tt_asw_3v3` (2 width + 1 source-to-VAPWR) | All PMOS bulk = `Vs` (iso N-well) |

### 2.2 Pre-Existing Defects in `ttsky25b-minimosbius` to Clean Up During Migration

1. **Recursive Verilog stub (`src/project.v`):** Currently `module tt_um_mosbius` instantiates `tt_um_mosbius mosbius (...)` inside itself. Replace with a clean empty blackbox stub matching `TinyTapeout/ttihp-analog-template/src/project.v` so `yowasp-yosys` syntax check and shuttle integration are spotless.
2. **Top-level LVS pin name mismatch (`mag/tt_um_mosbius_lvs.out`):** Schematic `tt_um_mosbius.sch` exported `bus1..bus5, ibias, dat_in, enable, rst_n, dat_out` while the layout exported `ua[0..5], ui_in[0..2], uo_out[0]`, causing Netgen to report `Final result: Top level cell failed pin matching`. Fix by naming top-level schematic pins directly to the Tiny Tapeout wrapper ports (`ua[0..5]`, `ui_in[0..2]`, `uo_out[0]`, `clk`, `VDPWR`, `VAPWR`, `VGND`, plus tied-off outputs).
3. **Unused digital outputs:** Tiny Tapeout Analog Specs explicitly prohibit floating digital output pins. Tie `uo_out[7:1]`, `uio_out[7:0]`, and `uio_oe[7:0]` to logic `0` using `sg13cmos5l_tielo` (recommended, safe against ESD/antenna and clean for LVS) or `VGND`, and mirror that connection in the top-level schematic so LVS verifies it.
4. **Stale files in `mag/` and repo root:** Remove Sky130-specific `mag/*.ext`, `mag/sky130_*`, `mag/backup/`, and `tt_block_3x2_pgvdd_pgvaa_ana.def` once migrated (or migrate into a clean branch/repo).

---

## 3. Phase 0: Environment, PDK & Reference Setup

### 3.1 Toolchain & Pinned PDK Versions

Ensure the local/container environment matches `TinyTapeout/tt-gds-action@ttihp27a` (`precheck/action.yml` and `custom_gds/action.yml`):

- **PDK:** `IHP-GmbH/IHP-Open-PDK` (`ihp-sg13cmos5l`), pinned commit **`89d42ee6d2fd9b50b86a1aada6fee6673c3e6008`** (installable via `ciel` / `TinyTapeout/ciel-action` or `IIC-OSIC-TOOLS` with `PDK=ihp-sg13cmos5l`).
- **Magic:** **≥ 8.3.657** (explicitly required by `tech/ihp-sg13cmos5l/def/analog/magic_init_project.tcl`), using `$PDK_ROOT/ihp-sg13cmos5l/libs.tech/magic/ihp-sg13cmos5l.magicrc`.
- **KLayout:** **0.30.12** (or 0.30.x matching `tt-gds-action@ttihp27a`), using `$PDK_ROOT/ihp-sg13cmos5l/libs.tech/klayout/tech/drc/ihp-sg13cmos5l.drc` and `.../lvs/sg13cmos5l.lvs`.
- **ngspice:** **≥ 42** with **OSDI / OpenVAF PSP 103.6** (`psp103_nqs.osdi`) enabled in `.spiceinit`.
- **Xschem:** **≥ 3.4.8** with `$PDK_ROOT/ihp-sg13cmos5l/libs.tech/xschem/xschemrc`.
- **Netgen:** with `$PDK_ROOT/ihp-sg13cmos5l/libs.tech/netgen/ihp-sg13cmos5l_setup.tcl`.
- **Tiny Tapeout Precheck:** Clone `TinyTapeout/tt-support-tools` (`main`) and test running `precheck/precheck.py --tech ihp-sg13cmos5l` locally.

### 3.2 Reference Assets to Fetch Before Starting

1. **Analog Template DEF:**
   `TinyTapeout/tt-support-tools` → `tech/ihp-sg13cmos5l/def/analog/tt_analog_2x2_pgvaa.def`
2. **Magic Init Script:**
   `TinyTapeout/tt-support-tools` → `tech/ihp-sg13cmos5l/def/analog/magic_init_project.tcl`
3. **Level Shifter & Analog Switch Reference:**
   `TinyTapeout/tt-multiplexer` (branch `dev-ihp-sg13cmos5l`) → `asw/ihp-sg13cmos5l/tt_asw_3v3/xschem/{lv2hv.sch,lv2hv.sym,tt_asw_3v3.sch,tb_rdson.sch}` and `asw/ihp-sg13cmos5l/tt_asw_3v3/mag/{lv2hv*.mag,Makefile}` + `tcl/rules.mak`.
4. **Template Workflows & Stub:**
   `TinyTapeout/ttihp-analog-template` → `.github/workflows/{gds.yaml,docs.yaml}`, `info.yaml`, `src/project.v`.

**Phase 0 Exit Gate:** Smoke-test `xschem` + `ngspice` (simulate a single `sg13_hv_nmos` DC sweep using `cornerMOShv.lib mos_tt`), `magic` (load `tt_analog_2x2_pgvaa.def`), and `klayout` (run `ihp-sg13cmos5l.drc` on an empty template GDS).

---

## 4. Phase 1: Schematic & Circuit Redesign

### 4.1 Critical Xschem / PDK Porting Conventions

- **MOSFET symbols:** Use `sg13cmos5l_pr/sg13_hv_nmos.sym`, `sg13_hv_pmos.sym`, `sg13_lv_nmos.sym`, `sg13_lv_pmos.sym` (or `*3.sym` where body is passed as parameter `body=...`).
- **Parameter names:** Replace Sky130 `nf` with IHP **`ng`** (number of gate fingers); set `m=1`, `mm_ok=1`, `spiceprefix=X`. PSP 103.6 subcircuits auto-compute `as/ad/ps/pd` from `w`, `ng`, `z1=0.34u`, `z2=0.38u` when `as=0`—do **not** carry over Sky130's `0.29` diffusion formulas.
- **Symbol orientation check:** Verify `D` vs `S` pin orientation on IHP symbols (`sg13_hv_nmos.sym` has `D` at top `-30`, `S` at bottom `+30`; `sg13_hv_pmos.sym` has `S` at top `-30`, `D` at bottom `+30`).
- **Model includes:** Replace Sky130 `.include ...tt.spice` blocks with:
  ```spice
  .lib cornerMOSlv.lib mos_tt
  .lib cornerMOShv.lib mos_tt
  .lib cornerCAP.lib cap_typ
  ```
  (and include `$PDK_ROOT/ihp-sg13cmos5l/libs.ref/sg13cmos5l_stdcell/spice/sg13cmos5l_stdcell.spice` or `.cdl` for digital simulation/LVS).

### 4.2 Custom Crossbar Switch: `mosbius_asw_3v3` (Highest-Impact Block)

Because `mosbius_asw_3v3` is instantiated **197 times**, its electrical performance and silicon area dictate the feasibility of the entire `2x2` chip.

1. **Level Shifter (`lv2hv` — `1.2 V VDPWR → 3.3 V VAPWR`):**
   - Adopt Sylvain Munaut's verified `lv2hv.sch` topology from `tt-multiplexer@dev-ihp-sg13cmos5l`:
     - Input LV complementary pair (`VDPWR`/`VGND`): 2× LV inverters (`sg13_lv_nmos` `W=0.75u, L=0.13u`; `sg13_lv_pmos` `W=1.5u, L=0.13u`) generating `in_n` and `in_p`.
     - Cross-coupled HV core (`VAPWR`/`VGND`): pull-down HV NMOS `M3/M4` (`sg13_hv_nmos` `W=1.4u, L=0.45u, ng=2`), cross-coupled HV PMOS `M5/M6` (`sg13_hv_pmos` `W=0.7u, L=0.40u, ng=1`), **series contention-weakening HV PMOS `M13/M14`** (`sg13_hv_pmos` `W=0.7u, L=0.40u, ng=1`) gated by the cross-coupled nodes.
     - Output HV buffers (`VAPWR`/`VGND`): 2× HV inverters (`sg13_hv_nmos` `W=0.7u, L=0.45u, ng=1`; `sg13_hv_pmos` `W=1.4u, L=0.40u, ng=2`) driving `tgon_n` and `tgon_p`.
   - **Optimization check:** Because MOSbius's transmission gate is much smaller than TT's chip-level pad switch (and switched quasi-statically by the shift register), verify whether `lv2hv` can be compacted further in layout (e.g., `W=0.45–0.7u` buffers, minimum `ng=1` where corner margins allow) **while maintaining guaranteed switching at `VDPWR = 1.08 V`, `VAPWR = 3.6 V`, `mos_sf` / `mos_ss`, `-40 °C` and `125 °C`**.

2. **Transmission Gate (`mosbius_asw_3v3`):**
   - **Omit `M3` pulldown** completely! Only instantiate the complementary HV pass transistors:
     - `MN_tg`: `sg13_hv_nmos`, `L = 0.45 µm`, bulk = `VGND`, gate = `tgon_p` (Wait: verify polarity of `tgon_p` vs `tgon_n` in `lv2hv`! In Sylvain's `tt_asw_3v3.sch`: `M1` PMOS gate = `tgon_n`, `M2` NMOS gate = `tgon_p` — verify with transient simulation that `ctrl=1` turns BOTH ON and `ctrl=0` turns BOTH OFF!).
     - `MP_tg`: `sg13_hv_pmos`, `L = 0.40 µm` (or `0.45 µm`), bulk = `VAPWR`, gate = `tgon_n`.
   - **Sizing target:** Characterize $R_{on}(V_{CM})$ across `0 V` to `3.3 V` (`mos_tt`, `mos_ss`, `mos_ff`):
     - Baseline starting point (matching Sky130's `60 µm / 180 µm` at `L=0.5 µm`, scaled for IHP CMOS5L mobility and shorter `L=0.40/0.45 µm`): try **`W_n ≈ 40–60 µm` (`L=0.45 µm`)** and **`W_p ≈ 100–140 µm` (`L=0.40 µm`)**.
     - **Target electrical spec:** Peak $R_{on} \le 150\text{–}200\ \Omega$ across `0–3.3 V` at `TT` (`≤ 250–300 Ω` at `SS`), OFF leakage `< 1 nA`, parasitic capacitance per switch comparable to or lower than Sky130.
     - **Target layout footprint:** **Width `≤ 14.88 µm` (31 sites × 0.48 µm)** and **Height `≤ 20–22 µm`** (`≤ 327 µm²/switch`, so 197 switches occupy `≤ 64,500 µm²`, i.e., ~51% of the `2x2` die!).

### 4.3 Digital Shift Register (`shift_reg`, `shift_reg_len8/7/6`)

1. **Standard Cell Mapping (`sky130_fd_sc_hd` → `sg13cmos5l_stdcell`):**

| Sky130 Cell (`2.72 µm` tall) | IHP SG13CMOS5L Equivalent (`3.78 µm` tall) | Width (`µm`) | Notes |
|---|---|---|---|
| `sky130_fd_sc_hd__dfrtp_1` | **`sg13cmos5l_dfrbpq_1`** (196×) | `12.96` | Single `Q` output, active-low `RESET_B`; narrower than `dfrbp_1` (`13.92 µm`) |
| `sky130_fd_sc_hd__and2_1` | **`sg13cmos5l_and2_1`** (196×) | `2.40` | Gates `Q` with `enable` |
| `sky130_fd_sc_hd__clkinv_1` | **`sg13cmos5l_inv_1`** (26×) | `1.44` | Local column clock inverter (check drive for 8 FFs; upgrade to `inv_2` `1.92 µm` if transition time > 0.5 ns) |
| `sky130_fd_sc_hd__clkinv_16` | **`sg13cmos5l_inv_16`** (1×) | `9.12` | Global clock driver (`clk → clkb`); drives 26 column inverters |
| `sky130_fd_sc_hd__tap_1` | **Not needed** | — | `sg13cmos5l_stdcell` includes built-in N-well/P-sub taps (`FP_TAPCELL_DIST = 0`) |
| Tie-low for unused outputs | **`sg13cmos5l_tielo`** (1–2×) | `1.92` | Drives unused `uo_out[7:1]`, `uio_out[7:0]`, `uio_oe[7:0]` cleanly to `0` |

2. **Pin & Power Changes:**
   - Remove `VPB`/`VNB` subcircuit ports from `shift_reg`, `shift_reg_len8`, `shift_reg_len7`, `shift_reg_len6`; `sg13cmos5l_stdcell` cells use only `VDD` (`VDPWR`) and `VSS` (`VGND`).
   - Verify clock-chain hold-time margin across `SS`/`FF` corners at `1.2 V` (`1.08 V`–`1.5 V`), especially across column boundaries where `clkb` feeds different local `inv_1`/`inv_2` buffers (confirm data flows counter to clock propagation direction, or add small buffer/delay cells `sg13cmos5l_dlygate4sd1` if hold margin is tight).
   - Keep the exact **196-bit shift register bit ordering** (`reg[0]` to `reg[195]`) identical to `ttsky25b-minimosbius` so any programming scripts/bitstream generators remain 100% compatible!

### 4.4 Analog Core Blocks: Device Mapping & Re-Sizing (`gm/ID` Methodology)

Because IHP `sg13_hv_nmos` ($V_{th} \approx 0.70\text{ V}$, $L_{\min}=0.45\ \mu\text{m}$) and `sg13_hv_pmos` ($V_{th} \approx -0.65\text{ V}$, $L_{\min}=0.40\ \mu\text{m}$) have different $\mu C_{ox}$, $V_{th}$, and $g_m/g_{ds}$ than Sky130 `g5v0d10v5`, **do not merely copy Sky130 W/L values verbatim**. Characterize `sg13_hv_nmos` and `sg13_hv_pmos` at `L = 0.45/0.5 µm` and `L = 1.0 µm` ($I_D/W$, $g_m/I_D$, $g_m r_o$, $V_{DS,\text{sat}}$, $f_T$) first, then resize each block to match or improve upon Sky130 performance:

1. **`mirror_n` (N-type current bias & 2× programmable current sinks, `Ibias = 100 µA`):**
   - Replace `nfet_g5v0d10v5` (`L=1 µm`, `W=10 µm` unit / `20 µm` 2x) with `sg13_hv_nmos` (`L=1.0 µm`, bulk = `VGND`).
   - Size unit width `W_unit` so that at `I_D = 100 µA`, $V_{GS}$ leaves comfortable compliance and $V_{DS,\text{sat}} \approx 0.25\text{–}0.35\text{ V}$ (expect `W_unit ≈ 8–12 µm`, `ng=2`, matching `1x/2x/3x/4x` binary-weighted currents: `100/200/300/400 µA`).
   - Retain unit-finger matching and dummy fingers on both ends of the common-centroid/interdigitated array.

2. **`mirror_p` (P-type bias & 2× programmable current sources, referenced to `mirror_n` `iout_fixed = 100 µA`):**
   - Replace `pfet_g5v0d10v5` (`L=1 µm`, `W=30 µm` unit / `60 µm` 2x) with `sg13_hv_pmos` (`L=1.0 µm`, bulk = `VAPWR`).
   - Size `W_unit` according to IHP's $\mu_n/\mu_p$ ratio (typically ~2.5–3×, so `W_unit ≈ 25–35 µm`, `ng=6`) to achieve matching $V_{SD,\text{sat}} \approx 0.25\text{–}0.35\text{ V}$ at `100 µA`. Preserve dummy fingers.

3. **`ota_n` (5T N-type OTA with programmable tail `200–800 µA` & switchable diode load):**
   - **Bulk change (mandatory):** Connect input differential pair `XM4`/`XM5` (`sg13_hv_nmos`, `L=0.5 µm`) and dummy `XM11` bulk to **`VGND`** (no deep N-well in CMOS5L).
   - **LV inverter replacement:** Replace the discrete Sky130 `XM7`/`XM8` inverter (`ctrl_diode → ctrl_diode_b`) with either `sg13cmos5l_inv_1` or `sg13_lv_nmos` (`W=0.75u, L=0.13u`) + `sg13_lv_pmos` (`W=1.5u, L=0.13u`) powered by `VDPWR`/`VGND`.
   - **Re-sizing:** Size diff pair (`L=0.5 µm`, `W ≈ 35–45 µm`), PMOS active mirror load (`L=1.0 µm`, `W ≈ 50–70 µm`), and tail mirror (`L=1.0 µm`, `2×` unit of `mirror_n` so base tail = `200 µA`, programmable `200/400/600/800 µA`). Verify DC open-loop gain (`> 30–35 dB`), CMRR, ICMR (explicitly documenting the body-effect shift in $V_{CM,\min}$), and unity-gain stability (`PM > 60°`) in both 1-stage and 2-stage configurations.

4. **`diff_n` (N-type differential pair with programmable tail & optional `ctrl_source` tie-to-GND):**
   - **Bulk change (mandatory):** Tie diff pair `XM1`/`XM2` and dummy `XM3` bulk to **`VGND`**.
   - Match diff-pair and tail sizing with `ota_n`; verify AC gain, DC transfer curve, and `ctrl_source=1` (common-source grounded mode) vs. `ctrl_source=0` (tail-current mode).

5. **`diff_p` (P-type differential pair with programmable tail & optional `ctrl_source` tie-to-VAPWR):**
   - **Design decision (Body-tied vs. `VAPWR`-tied N-well):**
     - *Preferred (parity with Sky130):* Keep isolated N-well tied to `itail` (`B = itail`) for zero body effect, enforcing **`NW.b1 ≥ 1.8 µm`** spacing from any `VAPWR`-tied N-well (such as adjacent `mirror_p` or switches). Verify in layout that the extra `1.8 µm` halo fits easily in the analog row.
     - *Fallback (if tight on area):* Tie N-well to `VAPWR` (matching `diff_n`'s substrate-tied symmetry). Document chosen option in `docs/info.md`.
   - Size PMOS diff pair (`L=0.5 µm`, `W ≈ 100–130 µm`) and tail (`L=1.0 µm`, `2×` unit of `mirror_p`).

6. **`nmos_prog` (×2: `nfeta`, `nfetb` — programmable `1x/2x/3x/4x` NMOS):**
   - **Bulk change (mandatory):** Tie `XM1`/`XM2`/`XM3`/`XM4` bulk to **`VGND`** (no deep N-well).
   - Size `L = 0.5 µm`, unit `W ≈ 10 µm` (`1x` base + `1x` switched + `2x` switched → `10/20/30/40 µm`). Verify `I_D vs V_GS`, `I_D vs V_DS`, and $f_T$ across all 4 width settings with `ctrl_source = 1` (grounded source) and `ctrl_source = 0` (floating source / source follower).

7. **`pmos_prog` (×2: `pfeta`, `pfetb` — programmable `1x/2x/3x/4x` PMOS):**
   - Same isolated N-well decision as `diff_p` (preferred: keep `B = Vs` in isolated N-well per `pfeta`/`pfetb` with `NW.b1 ≥ 1.8 µm` clearance to other N-wells).
   - Size `L = 0.5 µm`, unit `W ≈ 25–35 µm` to balance NMOS/PMOS drive strength (`1x/2x/3x/4x` scaling).

### 4.5 Top-Level Schematic (`tt_um_mosbius.sch`) & Pad Model (`pad_model.sch`)

- **Top-level schematic (`xschem/tt_um_mosbius.sch`):**
  - Expose exact Tiny Tapeout pin names at top level: `VAPWR`, `VDPWR`, `VGND`, `clk`, `ui_in[0]`, `ui_in[1]`, `ui_in[2]`, `uo_out[0]`, `ua[0..5]`, plus tie-off `sg13cmos5l_tielo` connected to `uo_out[7:1]`, `uio_out[7:0]`, `uio_oe[7:0]`. (Keep unused inputs `ena`, `rst_n`, `ui_in[7:3]`, `uio_in[7:0]`, `ua[7:6]` documented cleanly for LVS).
- **Pad model (`xschem/pad_model.sch`):**
  - Update the Sky130 `tt_asw_3v3` model inside `pad_model.sch` to IHP SG13CMOS5L's actual chip-level analog switch (`sg13_hv_pmos` `W=375.44u, L=0.40u, ng=19`, `sg13_hv_nmos` `W=131.22u, L=0.45u, ng=9`, plus OFF-state parasitics of unselected mux switches on the shared analog bus, and `R_pad`/`C_pad`/`L_bond` matching TT IHP QFN breakout specs).

**Phase 1 Exit Gate:** All schematics netlist cleanly in `xschem` under `PDK=ihp-sg13cmos5l` with zero missing symbols, zero syntax errors, and zero Sky130 references remaining.

---

## 5. Phase 2: Pre-Layout Simulation & Verification Plan

Migrate all 16 existing Sky130 testbenches (`xschem/tb_*.sch`) and add targeted CMOS5L corner testbenches. Every testbench must update `VDPWR` from `1.8 V` → **`1.2 V`** (and digital pulse amplitudes `0 → 1.2 V`), keep `VAPWR = 3.3 V` and `Ibias = 100 µA`, and use `cornerMOSlv.lib` / `cornerMOShv.lib`.

### 5.1 Verification Matrix & Acceptance Criteria

| Testbench | Scope | Corners / Sweeps | Acceptance Criteria |
|---|---|---|---|
| **`tb_mosbius_asw_3v3`** *(NEW)* | `lv2hv` + `mosbius_asw_3v3` TG | `mos_tt/ss/ff/sf/fs`; `VDPWR ∈ {1.08, 1.2, 1.5}V`; `VAPWR ∈ {3.0, 3.3, 3.6}V`; `T ∈ {-40, 25, 125}°C` | Level shifter flips cleanly with rail-to-rail `0/VAPWR` outputs across **all** PVT corners; static `I_VAPWR < 1 µA`; peak $R_{on} \le 200\ \Omega$ (`TT`) / $\le 300\ \Omega$ (`SS`) over `Vcm = 0..3.3 V`; OFF isolation $> 60\text{ dB}$ at 1 MHz |
| **`tb_shift_reg`** | `shift_reg_short` + full 196-bit chain clock loading | `mos_tt/ss/ff`; `VDPWR ∈ {1.08, 1.2, 1.5}V`; `f_clk = 10 MHz` | Correct 196-bit serial shift, async `rst_n` clears all bits to `0`, `enable=0` forces all switch controls to `0`, no setup/hold races across column boundaries |
| **`tb_mirror_n`**, **`tb_mirror_p`** | Current mirrors | `Ibias = 100 µA`; codes `00..11`; `Vout` sweep `0..3.3 V`; `TT/SS/FF` | Accurate `1x/2x/3x/4x` (`100/200/300/400 µA`) within `< 5%` systematic error; compliance headroom `< 0.4 V` at `400 µA` |
| **`tb_nmos_prog`**, **`tb_pmos_prog`** | Programmable FETs | Codes `00..11`, `ctrl_source ∈ {0,1}`, `Vgs`/`Vds` sweeps | Monotonic `1x/2x/3x/4x` $I_D$ scaling; document `nmos_prog` body effect when `Vs > 0` |
| **`tb_diff_n`**, **`tb_diff_p`** | Diff pairs | Tail codes `00..11`, DC transfer, AC gain, ICMR sweep | Balanced differential gain; confirm `diff_n` ICMR lower bound with `B = VGND` stays usable (`< 1.2 V`) |
| **`tb_ota_n_cmrr`**, **`tb_ota_n_loopgain`** | 5T OTA standalone | Tail codes `00..11`, `ctrl_diode ∈ {0,1}`, `TT/SS/FF` | DC gain `> 30 dB`, CMRR `> 50 dB`, phase margin `> 60°` into 1 pF load, diode-mux mode works |
| **`tb_mosbius_nfeta_{vgs,vds,ft}`** | Full MOSbius crossbar + pad model | Programmed NMOS characterization through crossbar + `pad_model` | Matches reference FETs after accounting for crossbar + pad $R_{on}$ drop |
| **`tb_mosbius_dpn_{dc,ac}`** | Full MOSbius diff-pair config | Crossbar + `pad_model` | Expected gain, bandwidth, and bias points |
| **`tb_mosbius_ota_stab`**, **`tb_mosbius_ota2stage_stab`** | Full MOSbius 1-stage & 2-stage OTA | Crossbar + `pad_model` + compensation | Stable closed-loop unity-gain buffer (`PM > 45–60°`) |
| **`tb_mosbius_ringo`** | Full MOSbius 3-stage ring oscillator | Crossbar + `pad_model`, `1 pF` load | Reliable startup and sustained oscillation across `TT/SS/FF` |

**Phase 2 Exit Gate:** 100% of testbenches pass across `TT/SS/FF` (plus `SF/FS` for `lv2hv`) with metrics logged in a verification summary table.

---

## 6. Phase 3: Physical Floorplan & Layout Strategy (`2x2` `pgvaa`)

### 6.1 Exact `2x2` `pgvaa` Die Geometry & Pin Constraints

From `TinyTapeout/tt-support-tools/tech/ihp-sg13cmos5l/def/analog/tt_analog_2x2_pgvaa.def`:

- **Die Boundary (`DIEAREA` and mandatory `prBoundary.boundary` `189/4`):**
  `(0.000, 0.000)` to **`(404.160, 313.740)` µm** (`126,801 µm²`).
- **Standard-cell site grid:** `CoreSite` width `0.48 µm`, height `3.78 µm`, rows starting at `x = 2.88 µm` (830 sites wide = `398.40 µm`), `y = 3.78 µm` upwards.
- **Digital Pins (top edge, `Metal4`, `0.30 µm × 1.00 µm`, `y = 312.74..313.74 µm`, pitch `3.84 µm`):**
  - Key used pins (center X):
    - `ena`: `175.68 µm` *(unused input)*
    - `clk`: **`171.84 µm`**
    - `rst_n`: `168.00 µm` *(unused input; project uses `ui_in[2]`)*
    - `ui_in[0]` (`dat_in`): **`164.16 µm`**
    - `ui_in[1]` (`enable`): **`160.32 µm`**
    - `ui_in[2]` (`rst_n`): **`156.48 µm`**
    - `uo_out[0]` (`dat_out`): **`102.72 µm`**
  - Unused outputs to tie low (`sg13cmos5l_tielo`):
    - `uo_out[1..7]`: `98.88 µm` down to `75.84 µm`
    - `uio_out[0..7]`: `72.00 µm` down to `45.12 µm`
    - `uio_oe[0..7]`: `41.28 µm` down to `14.40 µm`
- **Analog Pins (bottom edge, `Metal4`, `3.00 µm × 1.00 µm`, `y = 0.00..1.00 µm`, pitch `24.48 µm`):**
  - `ua[0]` (`bus1`): `x = 174.18..177.18 µm` (center `175.68 µm`) — **CONNECTED**
  - `ua[1]` (`bus2`): `x = 149.70..152.70 µm` (center `151.20 µm`) — **CONNECTED**
  - `ua[2]` (`bus3`): `x = 125.22..128.22 µm` (center `126.72 µm`) — **CONNECTED**
  - `ua[3]` (`bus4`): `x = 100.74..103.74 µm` (center `102.24 µm`) — **CONNECTED**
  - `ua[4]` (`bus5`): `x = 76.26..79.26 µm` (center `77.76 µm`) — **CONNECTED**
  - `ua[5]` (`ibias`): `x = 51.78..54.78 µm` (center `53.28 µm`) — **CONNECTED**
  - `ua[6]`: `x = 27.30..30.30 µm` — **MUST STAY UNCONNECTED** (no `Metal4` within 0.5 µm ring, no `Via3` inside pin rect!)
  - `ua[7]`: `x = 2.82..5.82 µm` — **MUST STAY UNCONNECTED**
- **Power Stripes (`VDPWR`, `VGND`, `VAPWR`):**
  - Layer: **`Metal4`** (`50/0` drawing + `50/2` pin covering full LEF port rect).
  - Minimum width: **`2.1 µm`** (recommend **`2.4 µm`** per `magic_init_project.tcl`).
  - Vertical extent: `y_bottom ≤ 10.0 µm` and `y_top ≥ 303.74 µm` (recommend **`y = 5.0 µm` to `308.0 µm`** so stripes clear both top digital pins at `312.74 µm` and bottom analog pins at `1.00 µm` with generous margin).
  - Spacing: Keep ≥ `1.0 µm` between adjacent power stripes (`M4.b` minimum spacing is `0.21 µm`, wide-metal `M4.e/f` is `0.24 / 0.60 µm`; `1.0 µm`+ avoids all wide-metal spacing issues and keeps ports strictly non-abutting for `pin_check.py`).
  - Place stripes periodically across the full `404.16 µm` width (e.g., 1 triplet of `VDPWR` / `VGND` / `VAPWR` every ~`30–45 µm`, or aligned with every 2nd/3rd crossbar column) for low IR drop across the 197 switches and 10 analog blocks.

### 6.2 Floorplan Architecture & Area Budget (`404.16 × 313.74 µm`)

Evaluate two candidate column-array floorplans during early layout prototyping of `mosbius_asw_3v3`:

#### Option A (Recommended): Direct 26-Column Port with Compact `mosbius_asw_3v3`
Preserves the exact Sky130 logical column decomposition (`16 × col8`, `8 × col7`, `2 × col6`), making schematic-to-layout correspondence and bus routing trivial:
- **Horizontal budget (`404.16 µm` available):**
  - Column pitch = **`14.88 µm`** (31 `CoreSite` pitches × `0.48 µm`) → `26 × 14.88 µm = 386.88 µm`, leaving `17.28 µm` total left/right margin (`8.64 µm` per side for guard rings & edge clearance).
  - Within each `14.88 µm` column:
    - Shift register top strip: **1× `sg13cmos5l_dfrbpq_1` (`12.96 µm`) wide × 8 rows tall** (`8 × 3.78 µm = 30.24 µm`), plus **2 rows** of `sg13cmos5l_and2_1` (`5 × 2.40 = 12.0 µm` on row 1, `3 × 2.40 + 1 × inv_1 1.44 = 8.64 µm` on row 2 → `7.56 µm`). Total shift-register height = **`37.80 µm`**.
    - Switch stack: up to **8× `mosbius_asw_3v3` stacked vertically**, each `14.88 µm` wide × `20–22 µm` tall → **`160–176 µm`** tall.
- **Vertical budget (`313.74 µm` available):**
  - Top digital pins + routing channel (`clk`, `dat_in`, `enable`, `rst_n`, `dat_out`, `tielo` bus, `inv_16`): `y = 296..313.74 µm` (**`17.74 µm`**)
  - Shift-register strip (10 stdcell rows): `y = 258..296 µm` (**`37.80 µm`**)
  - Crossbar switch array (up to 8 switches high + 6-bus A/B horizontal tracks): `y = 82..258 µm` (**`176.0 µm`**)
  - Analog core row (all 10 analog blocks + `mirror_n`/`mirror_p` bias distribution + standalone `ota_n` switch & inverter): `y = 14..82 µm` (**`68.0 µm`**)
  - Bottom analog pins (`ua[0..5]`) + bus routing channel (`bus1..bus5`, `ibias`): `y = 0..14 µm` (**`14.0 µm`**)
  - **Total height:** `17.74 + 37.80 + 176.0 + 68.0 + 14.0 = 313.54 µm ≤ 313.74 µm`!

#### Option B (Contingency if `mosbius_asw_3v3` requires > `14.88 µm` width)
If `lv2hv` + transmission gate cannot achieve target $R_{on}$ cleanly within `14.88 µm` width:
- Fold the 196 switches into **18–20 columns × 10–11 switches tall** (column pitch **`19.20–21.60 µm`**, easily fitting 1× `dfrbpq_1` + 1× `and2_1` side-by-side at `15.36 µm` in only 5–6 stdcell rows = `22.68 µm` tall, leaving `~210–220 µm` height for 10–11 stacked switches of `~19–21 µm` height and `~55–65 µm` for the analog row).
- **Decision point:** Complete the layout of 1× `mosbius_asw_3v3` cell *first* (Milestone 3.1) before locking Option A vs. Option B.

### 6.3 Metal Stack Allocation (`Metal1`–`Metal4` Only)

Because SG13CMOS5L has **no `li1`** and **forbids `TopMetal1`**, enforce a strict routing discipline from day one:

| Layer | Primary Allocation | Key SG13CMOS5L DRC Rules (`sg13cmos5l_tech_default.json`) |
|---|---|---|
| `GatPoly` / `Activ` | Device fingers only (never long routing) | `Gat.a3 = 0.45 µm` (HV NMOS), `Gat.a4 = 0.40 µm` (HV PMOS), `Gat.a = 0.13 µm` (LV) |
| `Metal1` | Local transistor S/D straps, standard cell internal wiring & horizontal `VDD`/`VSS` stdcell rails | `M1.a = 0.16 µm`, `M1.b = 0.18 µm`, `Cnt.a = 0.16 µm`, `Cnt.b = 0.18 µm` (`0.20 µm` for ≥4×4 array) |
| `Metal2` | Vertical local column interconnects (`Q → AND → lv2hv.ctrl`, switch `mod` terminals to analog block ports) | `Mn.a = 0.20 µm`, `Mn.b = 0.21 µm`, `V1.a = 0.19 µm`, `V1.b = 0.22 µm` (`0.29 µm` for ≥3×3 array) |
| `Metal3` | **Horizontal 6-bus A/B analog crossbar tracks** (route wide, e.g., `0.8–1.2 µm` width, `≥ 0.4 µm` spacing to minimize bus $R$ and bus-to-bus crosstalk) + horizontal shift-register `clkb`/`ena`/`rstb` rails | `Mn.a = 0.20 µm`, `Mn.b = 0.21 µm`, wide metal (`W > 0.39 µm` & run `> 1.0 µm`) spacing **`Mn.e = 0.24 µm`**; (`W > 10 µm`) **`Mn.f = 0.60 µm`** |
| `Metal4` | **Vertical PDN stripes (`VDPWR`, `VGND`, `VAPWR`, width `2.4 µm`)**, top digital pin drops (`y=312.74..313.74`), bottom analog pin drops (`ua[0..5]`, `y=0..1.0`, width `3.0 µm`), and vertical analog jumpers between blocks and crossbar | Same `Mn.*` rules; `V3.a = 0.19 µm`, `V3.b = 0.22 µm` (`0.29 µm` for ≥3×3 array); power pins min width **`2.1 µm`** |
| `TopMetal1` | **FORBIDDEN** (`TopMetal1.drawing/pin/label` fail precheck) | Do not draw |

### 6.4 Critical SG13CMOS5L Physical Design Rules & Tooling Pitfalls

1. **Thick Gate Oxide (`ThickGateOx`):**
   - `TGO.a/b = 0.27 µm` (overlap over Activ/GatPoly), `TGO.c/d = 0.34 µm` (spacing to LV Activ/GatPoly), `TGO.e/f = 0.86 µm` (minimum width/spacing). Keep LV (`1.2 V`) and HV (`3.3 V`) regions clearly separated inside `lv2hv` and between the shift register and switch array.
2. **N-Well Rules:**
   - `NW.a = 0.62 µm` (min width), `NW.b = 0.62 µm` (same potential spacing), **`NW.b1 = 1.80 µm` (different potential spacing — critical around `VDPWR` vs. `VAPWR` vs. isolated `diff_p`/`pmos_prog` N-wells!)**.
   - HV N-well enclosures: `NW.c1/d1/e1/f1 = 0.62 µm` (vs. `0.31/0.24 µm` for LV).
3. **Latchup & Taps:**
   - `LU.a / LU.b = 20.0 µm` maximum distance from any P-diff to N-tap (`ntap1`) and any N-diff to P-tap (`ptap1`). Add continuous substrate/well tap guard straps in `mosbius_asw_3v3` and around every analog core block.
4. **Antenna Rules (`Ant.a–g`):**
   - `Ant.a/b = 200`, `Ant.c/d = 20`, `Ant.f = 500`. Long horizontal analog buses (`bus_A/B[1..6]`, ~380 µm wide) connect to `nmos_prog`/`pmos_prog`/`diff_n`/`diff_p`/`ota_n` gates via switches, and `clkb` spans ~380 µm across 26 columns. Use `Metal3`/`Metal4` jumpers near gate contacts or instantiate `sg13cmos5l_antennanp` / `dantenna` diodes if KLayout antenna DRC flags any net.
5. **Layout Tooling Choice (Magic vs. KLayout PyCells):**
   - **Recommended:** Follow Sylvain Munaut's proven `tt-multiplexer` CMOS5L flow—draw hierarchical `.mag` layouts in **Magic (≥ 8.3.657)** using `ihp-sg13cmos5l.magicrc` and Magic's PDK device generators (`ihp-sg13cmos5l-fet.tcl`), instantiate `sg13cmos5l_stdcell` GDS/LEF cells cleanly, export GDS & `-pinonly` LEF via Magic Tcl scripts (`tcl/rules.mak`), and run **KLayout** (`ihp-sg13cmos5l.drc` & `sg13cmos5l.lvs`) for final signoff.
   - **Caution on KLayout PyCells:** If using KLayout PyCells (`nmosHV`/`pmosHV`) directly, explicitly audit every generated device for IHP-Open-PDK issue #1267 (missing gate contacts and undersized S/D Metal1 on wide multi-finger transistors).
   - **Cell Naming:** Every GDS cell name must match `^[A-Za-z0-9_$-]+$` (no spaces, dots, brackets, or colons; enforced by precheck's `Cell name check`).
   - **Hierarchy:** Keep `.mag` / `.gds` hierarchical (do not flatten top-level standard cells or analog blocks).

### 6.5 Bottom-Up Layout Execution Order

1. **Step 3.1:** Layout `lv2hv` and `mosbius_asw_3v3` → DRC + LVS + PEX (`tb_mosbius_asw_3v3`) → lock exact cell dimensions (`W × H`) and choose Floorplan Option A vs. Option B.
2. **Step 3.2:** Layout column macros (`mosbius_col8`, `mosbius_col7`, `mosbius_col6`) integrating `sg13cmos5l_dfrbpq_1`, `sg13cmos5l_and2_1`, `sg13cmos5l_inv_1`, and `mosbius_asw_3v3` stack + local power taps → DRC + LVS per column.
3. **Step 3.3:** Layout the 10 analog core blocks (`mirror_n`, `mirror_p`, `ota_n`, `diff_n`, `diff_p`, `nmos_prog`, `pmos_prog`) using common-centroid / interdigitated finger matching with dummy fingers → DRC + LVS + PEX per block.
4. **Step 3.4:** Initialize `tt_um_mosbius.mag` from `tt_analog_2x2_pgvaa.def` + `magic_init_project.tcl` (drawing `prBoundary.boundary` `189/4` and `Metal4` power stripes `VDPWR`, `VGND`, `VAPWR` ≥ `2.1 µm` wide), place all 26 columns, `sg13cmos5l_inv_16`, `sg13cmos5l_tielo`, standalone `ota_n` switch, and 10 analog core blocks; route 6 A/B buses, digital I/Os, unused output tie-offs, and `ua[0..5]` analog pins (`ua[6..7]` strictly clear).
5. **Step 3.5:** Export `gds/tt_um_mosbius.gds` and `lef/tt_um_mosbius.lef` (with `lef write ... -hide -pinonly` so LEF ports match `Metal4.pin` polygons in GDS).

---

## 7. Phase 4: Extraction, LVS, Post-Layout Simulation & Precheck Signoff

### 7.1 Dual LVS Verification (Zero Pin Errors Required)

Run **both** LVS flows and require 100% clean match including top-level pin names:
1. **Magic + Netgen LVS** (following `tt-multiplexer/tcl/rules.mak`):
   - Extract `tt_um_mosbius.lvs.spice` via Magic (`ihp-sg13cmos5l.magicrc`).
   - Netlist `xschem/tt_um_mosbius.sch` via Xschem.
   - Compare with Netgen using `$PDK_ROOT/ihp-sg13cmos5l/libs.tech/netgen/ihp-sg13cmos5l_setup.tcl`.
   - Gate: `Final result: Circuits match uniquely.` with **0 property errors** and **0 port errors**.
2. **KLayout LVS (Signoff cross-check):**
   - Run `$PDK_ROOT/ihp-sg13cmos5l/libs.tech/klayout/tech/lvs/run_lvs.py` against `gds/tt_um_mosbius.gds` and the Xschem SPICE netlist.

### 7.2 Post-Layout Parasitic Extraction (PEX) Simulation

Extract C+R (or C-only first, then R+C on critical buses) parasitics (`magic_extract_pex.tcl`) and re-run:
- `mosbius_asw_3v3` ($R_{on}$ including Metal1–Metal4 via/finger resistance and `lv2hv` switching delay across corners)
- `ota_n` (gain, phase margin, CMRR with extracted interconnect caps)
- `shift_reg` (clock skew and hold-time check across all 26 columns at `1.08 V`–`1.5 V`)
- Full-chip `tb_mosbius_ota_stab` and `tb_mosbius_ringo` (validating crossbar bus RC loading on 6-bus A/B interconnect).

### 7.3 Local Tiny Tapeout Precheck (`tt-support-tools/precheck/precheck.py`)

Run the exact CI precheck locally against `gds/tt_um_mosbius.gds` (with `lef/tt_um_mosbius.lef`, `src/project.v`, `info.yaml`) using `--tech ihp-sg13cmos5l`. All **10 active checks** for `ihp-sg13cmos5l` must pass:

1. **KLayout pin label overlapping drawing** (`pin_label_purposes_overlapping_drawing.rb.drc`)
2. **KLayout SG13CMOS5L DRC** (`$PDK_ROOT/ihp-sg13cmos5l/libs.tech/klayout/tech/drc/ihp-sg13cmos5l.drc`) — **0 violations**
3. **KLayout zero area** (`zeroarea.rb.drc`)
4. **KLayout Checks** — top cell name matches `info.yaml:top_module`, **0 forbidden layers** (`TopMetal1.drawing/pin/label`), `prBoundary.boundary` (`189/4`) present
5. **Pin check** (`pin_check.py`) — LEF `SIZE 404.160 BY 313.740`, all 51 template signal pins match `tt_analog_2x2_pgvaa.def` layer/rect, `VDPWR`/`VGND`/`VAPWR` on `Metal4` with width `≥ 2.1 µm` and `by ≤ 10 µm` / `ty ≥ 303.74 µm`, zero overlapping/abutting pins, every LEF port backed by `Metal4.pin` (`50/2`) in GDS
6. **Boundary check** — GDS bounding box and `prBoundary.boundary` polygon both equal `(0, 0)` to `(404.160, 313.740)` µm exactly (no stray shapes outside die area!)
7. **Layer check** — every layer/datatype in GDS is inside `valid_layers_ihp_sg13cmos5l` (catches any accidental `nBuLay`, `TopMetal1`, or scratch layers)
8. **Cell name check** — all cell names match `[A-Za-z0-9_$-]`
9. **Analog pin check** — `ua[0..5]` have adjacent `Metal4` or `Via3` AND non-empty `info.yaml` pinout descriptions; `ua[6..7]` have **no** adjacent `Metal4` or `Via3`
10. **Verilog syntax check** — `yowasp-yosys -p 'read_verilog -sv "src/project.v"'` passes cleanly

*(Also verify `tt_tool.py --create-png --pdk ihp-sg13cmos5l` renders a clean GDS preview.)*

---

## 8. Phase 5: Repository, Configuration & CI Migration

Update the repository files to match `TinyTapeout/ttihp-analog-template` and `ttihp27a`:

### 8.1 `info.yaml`
- Change `tiles: "3x2"` → **`tiles: "2x2"`**
- Change `uses_3v3: true` → **`uses_vapwr: true`**
- Keep `analog_pins: 6`, `language: "Analog"`, `clock_hz: 0`, `yaml_version: 6`
- Update `description` (e.g., `"a mosbius style chip in a 2x2 tt ihp cmos5l slot"`)
- Confirm `top_module` (keep `"tt_um_mosbius"` or namespace with username if required for `ttihp27a` submission uniqueness — ensure exact match with `gds/<top>.gds`, `lef/<top>.lef`, GDS top cell, LEF `MACRO`, and `src/project.v`)
- Verify `pinout` section retains `ui[0..2]`, `uo[0]`, `ua[0..5]` and leaves unused pins `""`.

### 8.2 `src/project.v`
Replace the recursive Sky130 stub with a clean blackbox module matching `ttihp-analog-template`:
```verilog
`default_nettype none

module tt_um_mosbius (
    input  wire       VGND,
    input  wire       VDPWR,    // 1.2V digital core power supply
    input  wire       VAPWR,    // 3.3V analog power supply
    input  wire [7:0] ui_in,    // Dedicated inputs (ui_in[0]=dat_in, ui_in[1]=enable, ui_in[2]=rst_n)
    output wire [7:0] uo_out,   // Dedicated outputs (uo_out[0]=dat_out)
    input  wire [7:0] uio_in,   // IOs: Input path
    output wire [7:0] uio_out,  // IOs: Output path
    output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
    inout  wire [7:0] ua,       // Analog pins, ua[5:0] used (bus1..bus5, ibias)
    input  wire       ena,      // always 1 when the design is powered, so you can ignore it
    input  wire       clk,      // clock
    input  wire       rst_n     // reset_n (unused; shift reg reset is ui_in[2])
);

endmodule
```

### 8.3 `.github/workflows/gds.yaml` & `.github/workflows/docs.yaml`
- Update `runs-on:` from `ubuntu-24.04` → **`ubuntu-26.04`**
- Update `actions/checkout@v4` → **`actions/checkout@v7`**
- Update all `TinyTapeout/tt-gds-action/*@ttsky25b` → **`TinyTapeout/tt-gds-action/*@ttihp27a`**
- In `gds.yaml`, update `pdk: sky130A` → **`pdk: ihp-sg13cmos5l`**

### 8.4 Documentation & Cleanup
- Update `docs/info.md`:
  - Update slot size (`2x2` Tiny Tapeout IHP SG13CMOS5L slot), digital voltage (`1.2 V` `VDPWR`) vs. analog voltage (`3.3 V` `VAPWR`), and `196` shift-register bits / `197` transmission gates.
  - Document the CMOS5L architectural note that NMOS blocks (`ota_n`, `diff_n`, `nmos_prog`) are substrate-tied (`VGND`) due to the absence of deep N-well in SG13CMOS5L, along with updated simulated specs (OTA gain/GBW/ICMR, switch $R_{on}$, mirror ratios).
  - Document the exact 196-bit shift register bit map (ideally include or link the bitstream mapping table).
- Remove obsolete Sky130 artifacts (`tt_block_3x2_pgvdd_pgvaa_ana.def`, `mag/sky130_*`, `mag/*.ext`, `mag/backup/`, Sky130 `.spice` netlists) and commit `tt_analog_2x2_pgvaa.def`, new `mag/`, `xschem/`, `gds/<top>.gds`, and `lef/<top>.lef`.
- Push to a feature branch and verify **all three GitHub Actions workflows** (`gds`, `precheck`, `viewer`, plus `docs`) turn green.

---

## 9. Phased Execution Checklist & Risk Register for Hydrogen

### 9.1 Execution Checklist

- [ ] **Phase 0 — Environment:** Install/verify `ihp-sg13cmos5l` (`89d42ee6d2fd9b50b86a1aada6fee6673c3e6008`), Magic ≥ 8.3.657, KLayout 0.30.12, ngspice + PSP103.6 OSDI, Xschem ≥ 3.4.8, Netgen, `tt-support-tools`; fetch `tt_analog_2x2_pgvaa.def`, `magic_init_project.tcl`, and Sylvain's `lv2hv` reference.
- [ ] **Phase 1 — Schematics:**
  - [ ] Characterize `sg13_hv_nmos` and `sg13_hv_pmos` (`L=0.4/0.45/0.5/1.0 µm`) in ngspice.
  - [ ] Design & corner-verify `mosbius_asw_3v3` (`lv2hv` + compact HV TG, **no `M3` pulldown**).
  - [ ] Port `shift_reg`, `shift_reg_len8/7/6` to `sg13cmos5l_stdcell` (`dfrbpq_1`, `and2_1`, `inv_1`, `inv_16`, `tielo`).
  - [ ] Port & resize `mirror_n`, `mirror_p`, `ota_n`, `diff_n`, `diff_p`, `nmos_prog`, `pmos_prog` (all NMOS bulks tied to `VGND`).
  - [ ] Update `mosbius.sch`, `tt_um_mosbius.sch` (aligned TT pin names + tied-off unused outputs), and `pad_model.sch`.
- [ ] **Phase 2 — Pre-Layout Verification:** Run all 16 ported testbenches + new `tb_mosbius_asw_3v3` across PVT corners (`VDPWR = 1.08–1.5 V`, `VAPWR = 3.0–3.6 V`); confirm all acceptance criteria.
- [ ] **Phase 3 — Layout:**
  - [ ] Layout `lv2hv` + `mosbius_asw_3v3` → verify DRC, LVS, PEX, and lock Floorplan Option A (`26 × 14.88 µm`) vs. Option B (`18–20` folded columns).
  - [ ] Layout column cells (`mosbius_col8/7/6`) and all 10 analog core blocks → per-block DRC/LVS/PEX.
  - [ ] Assemble `tt_um_mosbius` inside `tt_analog_2x2_pgvaa.def` (`404.16 × 313.74 µm`), add `Metal4` power stripes (`≥ 2.1 µm`), tie off unused outputs, connect `ua[0..5]` (leave `ua[6..7]` clear), export `gds/` and `lef/`.
- [ ] **Phase 4 — Signoff:**
  - [ ] Magic + Netgen LVS: 0 device/property/port errors.
  - [ ] KLayout LVS (`sg13cmos5l.lvs`): 0 errors.
  - [ ] Post-layout PEX simulations pass (`mosbius_asw_3v3`, `ota_n`, `shift_reg`, `tb_mosbius_ota_stab`, `tb_mosbius_ringo`).
  - [ ] Local `tt-support-tools/precheck/precheck.py --tech ihp-sg13cmos5l`: all 10 checks pass.
- [ ] **Phase 5 — Repo & CI:** Update `info.yaml`, `src/project.v`, `.github/workflows/{gds,docs}.yaml`, `docs/info.md`; clean up Sky130 files; verify GitHub Actions (`gds`, `precheck`, `viewer`, `docs`) all pass.

### 9.2 Key Risks & Decisions to Confirm Early

| Risk / Open Decision | Impact | Mitigation / Decision Rule |
|---|---|---|
| `1.2 V → 3.3 V` level shifter fails to switch at `mos_sf`/`mos_ss` + `1.08 V` `VDPWR` + `3.6 V` `VAPWR` | High (switches stuck) | Validate `lv2hv` sizing in Phase 1 before any layout; increase `M3/M4` pull-down width or weaken `M5/M6`/`M13/M14` PMOS if needed |
| `mosbius_asw_3v3` wider than `14.88 µm` | Medium (floorplan shift) | Switch cleanly to Floorplan Option B (18–20 folded columns × 10–11 high) after Milestone 3.1 |
| `NW.b1 = 1.8 µm` spacing on isolated N-wells (`diff_p`, `pmos_prog`) consumes excess analog-row width | Low–Medium | Check area in Step 3.3; if tight, tie `diff_p`/`pmos_prog` N-wells to `VAPWR` and document body-effect parity with NMOS blocks |
| `Metal4` congestion between vertical PDN stripes (`≥ 2.1 µm`) and top digital / bottom analog pins | Medium | Keep `Metal4` PDN stripes strictly within `y = 5..308 µm` and offset X coordinates away from `ua[0..5]` drops and `Metal3→Metal4` bus risers |
| Antenna DRC violations on 380 µm horizontal buses or `clkb` net | Medium | Insert `Metal4` jumper bridges near FET gates or add `sg13cmos5l_antennanp` / `dantenna` protection cells |
| Shuttle `top_module` naming collision on `ttihp27a` | Low | Confirm with project owner whether to keep `tt_um_mosbius` or rename (e.g., `tt_um_<github_user>_minimosbius`) before Phase 5 |

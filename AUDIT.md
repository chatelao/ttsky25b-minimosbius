# Port Audit: `tt_um_mosbius` Migration to Tiny Tapeout IHP 27a (`ihp-sg13cmos5l`)

**Branch:** `ihp27a-cmos5l` (commit `ae122dd`)  
**Target Shuttle / PDK:** Tiny Tapeout IHP 27a (`ttihp27a`), `ihp-sg13cmos5l`, `2x2` analog slot (`pgvaa`, `404.16 × 313.74 µm`)  
**Audit Date:** 2026-12-06

---

## 1. Executive Summary

The core electrical and physical migration from Sky130 (`ttsky25b`, `3x2`) to IHP SG13CMOS5L (`ttihp27a`, `2x2`) is **functionally complete and passes all baseline signoff checks locally**:

| Check | Result | Notes |
| --- | --- | --- |
| Magic GDS/LEF build | **PASS** | `0` CIF errors; pure `Metal1`–`Metal4` stack (`TV1=0`, `TM1=0`) |
| Full KLayout DRC (`ihp-sg13cmos5l.drc`, `main`) | **PASS** | `0` errors across FEOL, BEOL, off-grid, angle, pin, forbidden rules |
| Magic + Netgen LVS | **PASS** | `Circuits match uniquely.` (`226/226` instances, `299/299` nets, `0` property errors) |
| KLayout Flat LVS (`run_lvs.py`) | **PASS** | `10,802` devices, `5,500` nets matched (`0` errors, `0` warnings; `--ignore_top_ports_mismatch`) |
| Tiny Tapeout Precheck (`precheck.py`) | **PASS** | `10/10` checks passed (`tt_um_mosbius.gds`, LEF, `info.yaml`, `src/project.v`) |
| Documentation Check (`tt_tool.py --check-docs`) | **PASS** | Passed with both `--pdk ihp-sg13cmos5l` and default `sky130A` |
| Lean C-PEX `ngspice` (TT 27 °C) | **PASS** | `mosbius_asw_3v3`: `Ron_max = 131.8 Ω`; `ota_n`: `31.34 dB`, `42.11 MHz` UGB, `86.02°` PM |
| **KLayout Antenna DRC (`antenna.drc`)** | **4 VIOLATIONS** | `Ant.b_Metal4` (2), `Ant.b_TopMetal1` (2) at `(7.77, 144.57..146.58)` — see §2.1 |
| **GitHub Actions Remote CI** | **NOT RUN** | Disabled on fork until enabled in GitHub UI — see §2.2 |

Below is a prioritized audit of remaining **gaps** and **opportunities for improvement** before shuttle submission.

---

## 2. Critical & High-Priority Gaps (Recommended Before Tapeout)

### 2.1 Antenna DRC Violations (4 Violations Found)
Running `/foss/pdks/ihp-sg13cmos5l/libs.tech/klayout/tech/drc/rule_decks/antenna.drc` (which is **not** included in the default `main` DRC table or `precheck.py`) reports **4 violations**:
- `Ant.b_Metal4` (×2) and `Ant.b_TopMetal1` (×2) on two `0.13 × 0.42 µm` LV transistor gates at:
  - `(7.77, 144.57; 7.90, 144.99)` (`#has_diode = 0`)
  - `(7.77, 146.16; 7.90, 146.58)` (`#has_diode = 0`)
- These correspond to a long `Metal4` digital input route (at the left edge of the shift-register array, `ui_in[0]` / `dat_in`) feeding a single minimum-size `sg13cmos5l_dfrbpq_1` gate without a protection diode.
- **Improvement:** Place an `sg13cmos5l_antennanp` diode (or break the long M4 segment with a lower-metal bridge near the receiver gate) on `ui_in[0]` (and audit `clk`, `ui_in[1]`, `ui_in[2]` as well), then re-run `antenna.drc` until `0` violations remain.

### 2.2 Remote GitHub Actions CI Has Not Executed
- `chatelao/ttsky25b-minimosbius` is a fork of `mattvenn/ttsky25b-minimosbius`, so GitHub keeps Actions workflows disabled until manually enabled at `https://github.com/chatelao/ttsky25b-minimosbius/actions`.
- Local precheck ran against PDK commit `89d42ee6...`, whereas `TinyTapeout/tt-gds-action/precheck@ttihp27a` pins `ihp-sg13cmos5l` to `e73adb4045731ddec21634146d536380057f6a26`. Minor rule-deck differences between PDK versions could surface only on GitHub Actions.
- Additionally, `.github/workflows/docs.yaml` matches `TinyTapeout/ttihp-analog-template` verbatim, which omits `with: pdk: ihp-sg13cmos5l` — `docs/action.yml` currently defaults `pdk` to `sky130A`. While `--check-docs` currently passes under both, explicitly passing `pdk: ihp-sg13cmos5l` is safer and future-proof.
- **Improvement:** Enable Actions on the fork, trigger `gds` and `docs` workflows on `ihp27a-cmos5l` (or merge to `main`), and verify all jobs (`gds`, `precheck`, `viewer`, `docs`) pass green on GitHub's pinned PDK.

### 2.3 Incomplete Post-Layout Verification Coverage
Current post-layout simulation is limited to **TT / 27 °C capacitance-only (C-PEX)** sanity checks on 2 blocks (`mosbius_asw_3v3` and `ota_n`). Gaps:
1. **No R+C parasitic extraction:** Long `Metal3`/`Metal4` analog buses (`bus1`–`bus6`), bias distribution (`vbias`), and power/ground straps (`VAPWR`, `VDPWR`, `VGND`) have unmodeled series resistance and IR drop.
2. **No PVT corner sweeps on PEX:** Only `mos_tt` at `27 °C` (`1.2 V` / `3.3 V`) was simulated post-layout. Worst-case `mos_ss` / `125 °C` (`1.08 V` / `3.0 V`) and `mos_ff` / `-40 °C` (`1.32 V` / `3.6 V`) should be checked for:
   - `mosbius_asw_3v3` worst-case `Ron_max`, level-shifter switching threshold margin (especially `VDPWR = 1.08 V` vs `VAPWR = 3.6 V`), and 167-switch aggregate static leakage.
   - `ota_n` DC gain, UGB, phase margin, and `diff_n`/`diff_p`/`mirror_n`/`mirror_p`/`nmos_prog`/`pmos_prog` biasing across corners.
3. **No full-chip post-layout mixed-signal simulation:** The 196-bit shift register (`shift_reg_len6/7/8` + `sg13cmos5l_inv_16` clock buffer + `ui_in[0..2]`/`uo_out[0]`) and end-to-end programmed analog configurations (e.g., `tb_mosbius_ringo`, `tb_mosbius_ota_stab`, `tb_mosbius_dpn_ac`) were not simulated on extracted netlists.
4. **No Monte Carlo mismatch analysis:** Analog matching blocks (`diff_n`, `diff_p`, `mirror_n`, `mirror_p`, `ota_n`) have not been checked for offset / mirror-ratio spread under SG13CMOS5L mismatch models.

### 2.4 Density DRC Not Checked Locally
- Only the `main` DRC table was executed. Although Tiny Tapeout inserts global metal/active fill at shuttle integration, running `rule_decks/density.drc` on `tt_um_mosbius.gds` would verify whether any local `Activ`, `GatPoly`, or `Metal1`–`Metal4` regions violate max-density limits (which shuttle fill cannot fix).

---

## 3. Medium-Priority Gaps & Technical Debt

### 3.1 Reproducibility: Layout Generator Scripts Are Not Committed
- The procedural generators that produced the migrated layouts (`gen_top.py`, `gen_sr_cols.py`, `gen_analog.py`, `build_mosbius_asw.tcl`, `gen_cols.py`) currently reside only in the local scratch workspace and are **not** checked into the repository.
- Without them, any future ECO (such as adding an antenna diode or tweaking a bus width) must be done manually in Magic instead of parametrically.
- **Improvement:** Clean up and commit the generator scripts under a `scripts/` (or `layout_gen/`) directory with a `Makefile` / README documenting how to reproduce all `.mag`, `.gds`, and `.lef` outputs inside `iic-osic-tools`.

### 3.2 KLayout LVS Caveats (Port Labels, Tap Extraction, Deep Mode)
1. **Top-level port label concatenation in Flat mode:** Subcell text labels (`A`, `D`, `Q`, `VDD`, `VSS`, `L_LO`, `mod`, `X`) on `Metal1`–`Metal4` merge onto top-level nets during flat extraction, requiring `--ignore_top_ports_mismatch` to pass `flag_missing_ports`.
2. **Tap extraction disabled (`--disable_tap_extraction`):** KLayout LVS skipped `ntap1`/`ptap1` device extraction, so well/substrate tie connectivity relied on DRC and Magic extraction rather than KLayout LVS tap checks.
3. **Deep mode skipped analog macros:** In `--run_mode=deep`, KLayout aligned and matched `mosbius_asw_3v3`, `shift_reg_len6/7/8`, and all 5 `sg13cmos5l_*` standard cells, but skipped the 7 analog macros (`diff_n`, `diff_p`, `mirror_n`, `mirror_p`, `nmos_prog`, `pmos_prog`, `ota_n`) and `tt_um_mosbius`.
4. **23 `MatchWithWarning` nets:** Internal `NET3` nodes of the 23 `sg13cmos5l_tielo` cells emitted `MatchWithWarning` in KLayout flat LVS.
- **Improvement:** Strip non-top-level pin labels (or move subcell labels to non-pin text layers) when streaming GDS, and verify KLayout LVS in strict port mode without `--ignore_top_ports_mismatch`.

### 3.3 Hardcoded `/pdk/` Paths & Leftover Sky130 Files in `xschem/`
- **Hardcoded `/pdk/` paths:** 18 schematics in `xschem/*.sch`, 18 netlists in `xschem/simulation/*.spice`, `xschem/tt_um_mosbius.sch`, and `xschem/xschemrc` fallback reference `/pdk/ihp-sg13cmos5l/...`. Standard `iic-osic-tools` environments mount PDKs at `/foss/pdks` (`$PDK_ROOT`), so opening or simulating these schematics in a fresh container will fail unless `/pdk` is symlinked.
  - **Improvement:** Replace `/pdk/` with `$::env(PDK_ROOT)/` (in `xschem` code blocks / `xschemrc`) or `$PDK_ROOT/`.
- **Legacy Sky130 files still tracked in `xschem/`:**
  - `xschem/tt_asw_3v3.sch`, `xschem/tt_asw_3v3_backup.sch`, `xschem/tt_asw_3v3.sym`
  - `xschem/and.sch`, `xschem/and.sym`, `xschem/dff.sch`, `xschem/dff.sym`, `xschem/clkinv.sch`, `xschem/clkinv.sym`
  - `xschem/simulation/tb_temp.spice` (contains 28 `sky130_fd_pr__*` transistor lines)
  - **Improvement:** Remove unused Sky130 legacy schematics/netlists (or archive them clearly) so `xschem/` is cleanly SG13CMOS5L-only.
- **Stale testbench netlists:** `xschem/simulation/tb_*.spice` (especially `tb_ota_n_loopgain.spice` and `tb_ota_n_cmrr.spice`) were not re-exported after updating `ota_n.sch` `M7`/`M8` to `0.74u`/`1.12u`.

### 3.4 Unused Layout Cells & Magic Extraction Warnings in `mag/`
- **Orphaned `.mag` files:** `mag/mosbius_col6.mag`, `mag/mosbius_col7.mag`, `mag/mosbius_col8.mag`, `mag/lv2hv.mag`, `mag/lv2hv_core.mag`, and `mag/lv2hv_dual_inv.mag` are tracked in git but are **not instantiated** in `mag/tt_um_mosbius.mag` (which instantiates `mosbius_asw_3v3` and `shift_reg_len6/7/8` directly). Keeping unused `.mag` cells risks confusion during future edits.
- **33 Magic extraction warnings:** `extract all` on `tt_um_mosbius` emits 33 warnings across the analog macros (`pmos_prog`: 4, `ota_n`: 6, `nmos_prog`: 4, `mirror_p`: 9, `mirror_n`: 4, `diff_p`: 4, `diff_n`: 2). Even though Netgen LVS matches uniquely, these warnings should be inspected and silenced if caused by benign dummy-device / well-overlap geometry.

---

## 4. Low-Priority Polish & Repository Hygiene

1. **Copyright Header Mismatch in `src/project.v`:** Line 2 lists `Copyright (c) 2025-2026 Harald Pretl / Matthias Schweikardt / Christoph Thomas / Thomas Moser / JKU IIC / MOSbius team`, whereas `info.yaml` and `LICENSE` list the original author (`Andrew Kang`). Align attribution cleanly (e.g., retain Andrew Kang and credit contributors/port authors appropriately).
2. **Stale Root / Test Files:**
   - `MIGRATION_PLAN_TTIHP27A_CMOS5.md` (51 KB planning doc) is still tracked in the repository root.
   - `test/requirements.txt` (`pytest==8.1.1`, `cocotb==1.8.1`) is an unused digital template leftover.
   - `README.md` only contains workflow badge links with no project summary or `ttihp27a` description.
3. **Datasheet Enhancements (`docs/info.md`):**
   - Adding a rendered layout image (< 512 KB), a pinout summary table, and the 196-bit shift-register bit-mapping documentation (currently noted as WIP in the original repo) will make the generated Tiny Tapeout datasheet much more usable during silicon bring-up.
4. **Electrical Margin Refinements:**
   - Verify whether `mosbius_asw_3v3` `Ron_max = 131.8 Ω` (TT 27 °C) meets target analog bandwidth/distortion specs across corners, and confirm the `1.3 µA` transient `VAPWR` current observed at `95 ns` settles to the `~108 pA` DC quiescent level well within the intended programming/hold timing window.

---

## 5. Prioritized Action Plan

| Priority | Item | Effort | Impact |
| --- | --- | --- | --- |
| **P0** | Fix the 4 `antenna.drc` violations (`Ant.b_Metal4` / `Ant.b_TopMetal1`) by adding antenna diode(s) on `ui_in[0]` (and check other digital inputs) | Small | Eliminates real silicon plasma-damage / foundry DRC risk |
| **P0** | Enable GitHub Actions on fork & verify `gds`, `precheck`, `viewer`, and `docs` pass on GitHub's pinned `ihp-sg13cmos5l` PDK | Small | Confirms official Tiny Tapeout submission pipeline is green |
| **P1** | Run PVT corner C-PEX + R+C PEX on `mosbius_asw_3v3`, `ota_n`, and key analog blocks + full-chip shift-register/matrix sanity sim | Medium | Validates silicon performance across process, voltage, temperature, and bus IR/RC |
| **P1** | Run `density.drc` locally to check for any max-density violations | Small | Prevents late shuttle-integration surprises |
| **P1** | Commit layout generator scripts under `scripts/` and fix `/pdk/` -> `$PDK_ROOT/` in `xschem/` | Small | Makes the design reproducible and portable |
| **P2** | Remove unused Sky130 `xschem/` files, orphaned `mag/` cells, `test/requirements.txt`, and `MIGRATION_PLAN_*.md`; fix `src/project.v` copyright header; pass `pdk: ihp-sg13cmos5l` in `docs.yaml` | Small | Clean, maintainable repository |
| **P2** | Audit the 33 Magic extraction warnings and clean subcell GDS pin labels for strict-port KLayout LVS | Medium | Tightens LVS signoff hygiene |

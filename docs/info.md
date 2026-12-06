<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the combined size of all images must be less than 1 MB.
-->

## How it works

A mini MOSbius analog programmable array in a 2x2 Tiny Tapeout slot (`ttihp27a`, `pgvaa` template) implemented on the IHP SG13CMOS5L (`ihp-sg13cmos5l`) process using dual power supplies (`VDPWR = 1.2 V` for low-voltage shift register and digital control logic, `VAPWR = 3.3 V` for high-voltage analog blocks and transmission-gate switches, `VGND = 0 V`) and a pure Metal1–Metal4 routing stack.

Contains the following blocks:
- (x2) NMOS, programmable width (`nmos_prog`)
- (x2) PMOS, programmable width (`pmos_prog`)
- (x1) N-type differential pair, programmable tail current (`diff_n`)
- (x1) P-type differential pair, programmable tail current (`diff_p`)
- (x1) N-type 5T-OTA, programmable tail current and diode-connected load option (`ota_n`)
- (x2) N-type current sources referenced to input bias current, programmable current (`mirror_n`)
- (x2) P-type current sources referenced to input bias current, programmable current (`mirror_p`)

6 internal busses (with 5 routed to external analog package pins `ua[4:0]` and `ibias` on `ua[5]`) are available to interconnect the blocks. Each bus contains A and B sides that can be shorted or isolated, switched through 167 custom 3.3 V level-shifted analog transmission gates (`mosbius_asw_3v3`) controlled by a 196-bit shift register (`shift_reg_len6/7/8`).

## How to test

- Supply `VDPWR = 1.2 V`, `VAPWR = 3.3 V`, and `VGND = 0 V`.
- Provide a 100 µA bias current into the `ibias` pin (`ua[5]`).
- Toggle `rst_n` (`ui[2]`) low then release high to reset the shift register to zero.
- Hold `enable` (`ui[1]`) low while shifting in bits so switch control outputs remain gated during programming.
- Clock in 196 configuration bits into the shift register using `clk` and `dat_in` (`ui[0]`), sampled on the rising edge of `clk`.
- Assert `enable` (`ui[1]`) high once programming completes to apply the configuration to the transmission gates.
- Analog I/O is available on `bus5` (`ua[4]`) through `bus1` (`ua[0]`). `dat_out` (`uo[0]`) exposes the shift register serial output for debugging.

## External hardware

- Microcontroller, Raspberry Pi, or digital pattern generator (1.2 V LVCMOS levels) to drive `clk`, `dat_in`, `enable`, and `rst_n`.
- 100 µA current source/sink and application-specific analog instrumentation connected to `ua[5:0]`.

## Verification Summary (`ihp-sg13cmos5l`)

- **Full KLayout DRC (`ihp-sg13cmos5l.drc`):** 0 DRC errors (`404.16 × 313.74 µm`, pure Metal1–Metal4, zero forbidden/TopMetal1 layers).
- **Magic + Netgen LVS:** `Circuits match uniquely.` (226/226 instances, 299/299 nets, 54/54 pins, 0 property errors, 0 mismatches).
- **KLayout Flat LVS (`run_lvs.py`):** `Status: PASS` (`10,802` devices and `5,500` nets matched with 0 errors and 0 warnings; non-symmetric active ports verified against layout labels).
- **Tiny Tapeout Precheck (`tt-support-tools`):** 10/10 checks passed (`tt_um_mosbius.gds`, LEF, `info.yaml`, `src/project.v`).
- **Lean C-PEX `ngspice` (TT 27 °C, 1.2 V / 3.3 V):**
  - `mosbius_asw_3v3` (32 extracted caps): clean switching (`vbus_on = 1.648 V`, `vbus_off = 80.1 µV`), `Ron_max = 131.8 Ω` (`Ron_mid = 105.8 Ω`).
  - `ota_n` (153 extracted caps, `CL = 10 pF`, `I0 = 100 µA`): `DC loop gain = 31.3 dB`, `UGB = 42.1 MHz`, `PM = 86.0°`.

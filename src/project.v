/*
 * Copyright (c) 2025-2026 Harald Pretl / Matthias Schweikardt / Christoph Thomas / Thomas Moser / JKU IIC / MOSbius team
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

// Blackbox interface for analog custom-GDS design (ttihp27a / ihp-sg13cmos5l)
(* blackbox *)
module tt_um_mosbius (
    input  wire       VGND,
    input  wire       VDPWR,    // 1.8v power supply
    input  wire       VAPWR,    // 3.3v power supply
    input  wire [7:0] ui_in,    // Dedicated inputs
    output wire [7:0] uo_out,   // Dedicated outputs
    input  wire [7:0] uio_in,   // IOs: Input path
    output wire [7:0] uio_out,  // IOs: Output path
    output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
    inout  wire [7:0] ua,       // Analog pins, ua[5:0] used (analog_pins: 6 in info.yaml)
    input  wire       ena,      // always 1 when the design is powered, so you can ignore it
    input  wire       clk,      // clock
    input  wire       rst_n     // reset_n - low to reset
);

endmodule

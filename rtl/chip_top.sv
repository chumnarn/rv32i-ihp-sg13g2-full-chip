// Pad-ring structure adapted from the official IHP SG13G2 LibreLane template.
`default_nettype none

module chip_top #(
    parameter integer NUM_VDD_PADS    = 1,
    parameter integer NUM_VSS_PADS    = 1,
    parameter integer NUM_IOVDD_PADS  = 1,
    parameter integer NUM_IOVSS_PADS  = 1,
    parameter integer NUM_INPUT_PADS  = 10,
    parameter integer NUM_OUTPUT_PADS = 8,
    parameter integer NUM_BIDIR_PADS  = 8,
    parameter integer NUM_ANALOG_PADS = 8
) (
`ifdef USE_POWER_PINS
    inout wire IOVDD,
    inout wire IOVSS,
    inout wire VDD,
    inout wire VSS,
`endif
    inout wire clk_PAD,
    inout wire rst_n_PAD,
    inout wire [NUM_INPUT_PADS-1:0]  input_PAD,
    inout wire [NUM_OUTPUT_PADS-1:0] output_PAD,
    inout wire [NUM_BIDIR_PADS-1:0]  bidir_PAD,
    inout wire [NUM_ANALOG_PADS-1:0] analog_PAD
);

    wire clk_core;
    wire rst_n_core;
    wire [NUM_INPUT_PADS-1:0]  input_core;
    wire [NUM_OUTPUT_PADS-1:0] output_core;
    wire [NUM_BIDIR_PADS-1:0]  bidir_in;
    wire [NUM_BIDIR_PADS-1:0]  bidir_out;
    wire [NUM_BIDIR_PADS-1:0]  bidir_oe;
    wire [NUM_ANALOG_PADS-1:0] analog_core;

    genvar i;
    generate
        for (i = 0; i < NUM_IOVDD_PADS; i = i + 1) begin : iovdd_pads
            (* keep *) sg13g2_IOPadIOVdd iovdd_pad (
`ifdef USE_POWER_PINS
                .iovdd(IOVDD), .iovss(IOVSS), .vdd(VDD), .vss(VSS)
`endif
            );
        end
        for (i = 0; i < NUM_IOVSS_PADS; i = i + 1) begin : iovss_pads
            (* keep *) sg13g2_IOPadIOVss iovss_pad (
`ifdef USE_POWER_PINS
                .iovdd(IOVDD), .iovss(IOVSS), .vdd(VDD), .vss(VSS)
`endif
            );
        end
        for (i = 0; i < NUM_VDD_PADS; i = i + 1) begin : vdd_pads
            (* keep *) sg13g2_IOPadVdd vdd_pad (
`ifdef USE_POWER_PINS
                .iovdd(IOVDD), .iovss(IOVSS), .vdd(VDD), .vss(VSS)
`endif
            );
        end
        for (i = 0; i < NUM_VSS_PADS; i = i + 1) begin : vss_pads
            (* keep *) sg13g2_IOPadVss vss_pad (
`ifdef USE_POWER_PINS
                .iovdd(IOVDD), .iovss(IOVSS), .vdd(VDD), .vss(VSS)
`endif
            );
        end
    endgenerate

    sg13g2_IOPadIn clk_pad (
`ifdef USE_POWER_PINS
        .iovdd(IOVDD), .iovss(IOVSS), .vdd(VDD), .vss(VSS),
`endif
        .p2c(clk_core), .pad(clk_PAD)
    );

    sg13g2_IOPadIn rst_n_pad (
`ifdef USE_POWER_PINS
        .iovdd(IOVDD), .iovss(IOVSS), .vdd(VDD), .vss(VSS),
`endif
        .p2c(rst_n_core), .pad(rst_n_PAD)
    );

    generate
        for (i = 0; i < NUM_INPUT_PADS; i = i + 1) begin : inputs
            sg13g2_IOPadIn input_pad (
`ifdef USE_POWER_PINS
                .iovdd(IOVDD), .iovss(IOVSS), .vdd(VDD), .vss(VSS),
`endif
                .p2c(input_core[i]), .pad(input_PAD[i])
            );
        end
        for (i = 0; i < NUM_OUTPUT_PADS; i = i + 1) begin : outputs
            sg13g2_IOPadOut30mA output_pad (
`ifdef USE_POWER_PINS
                .iovdd(IOVDD), .iovss(IOVSS), .vdd(VDD), .vss(VSS),
`endif
                .c2p(output_core[i]), .pad(output_PAD[i])
            );
        end
        for (i = 0; i < NUM_BIDIR_PADS; i = i + 1) begin : bidirs
            sg13g2_IOPadInOut30mA bidir_pad (
`ifdef USE_POWER_PINS
                .iovdd(IOVDD), .iovss(IOVSS), .vdd(VDD), .vss(VSS),
`endif
                .c2p(bidir_out[i]), .c2p_en(bidir_oe[i]),
                .p2c(bidir_in[i]), .pad(bidir_PAD[i])
            );
        end
        for (i = 0; i < NUM_ANALOG_PADS; i = i + 1) begin : analogs
            (* keep *) sg13g2_IOPadAnalog analog_pad (
`ifdef USE_POWER_PINS
                .iovdd(IOVDD), .iovss(IOVSS), .vdd(VDD), .vss(VSS),
`endif
                .padres(analog_core[i]), .pad(analog_PAD[i])
            );
        end
    endgenerate

    (* keep *) chip_core i_chip_core (
        .clk(clk_core), .rst_n(rst_n_core),
        .input_in(input_core), .output_out(output_core),
        .bidir_in(bidir_in), .bidir_out(bidir_out), .bidir_oe(bidir_oe),
        .analog(analog_core)
    );

endmodule

`default_nettype wire

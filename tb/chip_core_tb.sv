`timescale 1ns/1ps
`default_nettype none

module chip_core_tb;
    reg clk = 1'b0;
    reg rst_n = 1'b0;
    reg [9:0] input_in = 10'd0;
    wire [7:0] output_out;
    reg [7:0] host_data = 8'd0;
    wire [7:0] bidir_in = host_data;
    wire [7:0] bidir_out;
    wire [7:0] bidir_oe;
    tri [7:0] analog;
    integer i;

    chip_core dut (
        .clk(clk), .rst_n(rst_n),
        .input_in(input_in), .output_out(output_out),
        .bidir_in(bidir_in), .bidir_out(bidir_out), .bidir_oe(bidir_oe),
        .analog(analog)
    );

    always #5 clk = ~clk;

    task loader_write_byte;
        input mem_select;
        input [6:0] byte_address;
        input [7:0] byte_data;
        begin
            input_in = {byte_address, 1'b1, mem_select, 1'b1};
            host_data = byte_data;
            @(posedge clk);
            #1;
            input_in[2] = 1'b0;
        end
    endtask

    task loader_write_word;
        input [6:0] byte_address;
        input [31:0] word_data;
        begin
            loader_write_byte(1'b0, byte_address + 0, word_data[7:0]);
            loader_write_byte(1'b0, byte_address + 1, word_data[15:8]);
            loader_write_byte(1'b0, byte_address + 2, word_data[23:16]);
            loader_write_byte(1'b0, byte_address + 3, word_data[31:24]);
        end
    endtask

    initial begin
        input_in[0] = 1'b1;
        repeat (2) @(posedge clk);
        rst_n = 1'b1;

        loader_write_word(7'd0,  32'h00500093); // addi x1,x0,5
        loader_write_word(7'd4,  32'h00700113); // addi x2,x0,7
        loader_write_word(7'd8,  32'h002081b3); // add x3,x1,x2
        loader_write_word(7'd12, 32'h00302023); // sw x3,0(x0)
        loader_write_word(7'd16, 32'h0000006f); // jal x0,0

        input_in = 10'd0;
        repeat (7) @(posedge clk);
        #1;

        if (dut.data_memory[0] !== 32'd12) begin
            $display("FAIL: full-chip loader/run test, dmem[0]=%08x", dut.data_memory[0]);
            $fatal(1);
        end
        if (output_out[7] !== 1'b0) begin
            $display("FAIL: unexpected trap");
            $fatal(1);
        end
        $display("PASS: full-chip loader/run regression");
        $finish;
    end
endmodule

`default_nettype wire

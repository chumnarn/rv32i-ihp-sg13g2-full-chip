`timescale 1ns/1ps
`default_nettype none

module rv32i_core_tb;
    reg clk = 1'b0;
    reg rst_n = 1'b0;
    wire [31:0] instr_addr;
    reg  [31:0] instr_rdata;
    wire data_req;
    wire data_we;
    wire [3:0] data_be;
    wire [31:0] data_addr;
    wire [31:0] data_wdata;
    reg  [31:0] data_rdata;
    wire [31:0] pc;
    wire trap;

    reg [31:0] imem [0:63];
    reg [7:0] dmem [0:255];
    integer i;

    rv32i_core dut (
        .clk_i(clk), .rst_ni(rst_n),
        .instr_addr_o(instr_addr), .instr_rdata_i(instr_rdata),
        .data_req_o(data_req), .data_we_o(data_we), .data_be_o(data_be),
        .data_addr_o(data_addr), .data_wdata_o(data_wdata),
        .data_rdata_i(data_rdata), .pc_o(pc), .trap_o(trap)
    );

    always #5 clk = ~clk;
    always @* begin
        instr_rdata = imem[instr_addr[7:2]];
        data_rdata = {dmem[{data_addr[7:2],2'b11}],
                      dmem[{data_addr[7:2],2'b10}],
                      dmem[{data_addr[7:2],2'b01}],
                      dmem[{data_addr[7:2],2'b00}]};
    end

    always @(posedge clk) begin
        if (rst_n && data_req && data_we) begin
            if (data_be[0]) dmem[{data_addr[7:2],2'b00}] <= data_wdata[7:0];
            if (data_be[1]) dmem[{data_addr[7:2],2'b01}] <= data_wdata[15:8];
            if (data_be[2]) dmem[{data_addr[7:2],2'b10}] <= data_wdata[23:16];
            if (data_be[3]) dmem[{data_addr[7:2],2'b11}] <= data_wdata[31:24];
        end
    end

    task check_result;
        input condition;
        input [8*80-1:0] message;
        begin
            if (!condition) begin
                $display("FAIL: %0s (pc=%08x)", message, pc);
                $fatal(1);
            end
        end
    endtask

    initial begin
        for (i = 0; i < 64; i = i + 1) imem[i] = 32'h00000013;
        for (i = 0; i < 256; i = i + 1) dmem[i] = 8'h00;

        imem[0]  = 32'h00500093; // addi x1,x0,5
        imem[1]  = 32'h00700113; // addi x2,x0,7
        imem[2]  = 32'h002081b3; // add  x3,x1,x2 = 12
        imem[3]  = 32'h40118233; // sub  x4,x3,x1 = 7
        imem[4]  = 32'h00402023; // sw   x4,0(x0)
        imem[5]  = 32'h00002283; // lw   x5,0(x0)
        imem[6]  = 32'h00428463; // beq  x5,x4,+8
        imem[7]  = 32'h06300313; // skipped: addi x6,x0,99
        imem[8]  = 32'h00100313; // addi x6,x0,1
        imem[9]  = 32'h008003ef; // jal x7,+8
        imem[10] = 32'h06300413; // skipped
        imem[11] = 32'h00600123; // sb x6,2(x0)
        imem[12] = 32'h00204483; // lbu x9,2(x0)
        imem[13] = 32'h00201503; // lh x10,2(x0)
        imem[14] = 32'h00000000; // illegal: trap and hold

        repeat (2) @(posedge clk);
        rst_n <= 1'b1;
        repeat (15) @(posedge clk);
        #1;

        check_result(dut.registers[3] == 32'd12, "ADD result");
        check_result(dut.registers[4] == 32'd7, "SUB result");
        check_result(dut.registers[5] == 32'd7, "LW result");
        check_result(dut.registers[6] == 32'd1, "taken branch");
        check_result(dut.registers[7] == 32'd40, "JAL link");
        check_result(dut.registers[9] == 32'd1, "LBU result");
        check_result(dut.registers[10] == 32'd1, "LH result");
        check_result({dmem[3],dmem[2],dmem[1],dmem[0]} == 32'h00010007, "byte strobes");
        check_result(dut.registers[0] == 32'd0, "x0 hardwired");
        check_result(trap && pc == 32'd56, "illegal instruction trap");
        $display("PASS: RV32I core regression");
        $finish;
    end
endmodule

`default_nettype wire

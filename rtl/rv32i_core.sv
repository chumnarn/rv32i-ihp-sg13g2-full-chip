`default_nettype none

module rv32i_core #(
    parameter logic [31:0] RESET_VECTOR = 32'h0000_0000
) (
    input  wire         clk_i,
    input  wire         rst_ni,

    output wire [31:0]  instr_addr_o,
    input  wire [31:0]  instr_rdata_i,

    output reg          data_req_o,
    output reg          data_we_o,
    output reg  [3:0]   data_be_o,
    output reg  [31:0]  data_addr_o,
    output reg  [31:0]  data_wdata_o,
    input  wire [31:0]  data_rdata_i,

    output wire [31:0]  pc_o,
    output reg          trap_o
);

    reg [31:0] pc_q;
    reg [31:0] registers [0:31];

    wire [6:0] opcode = instr_rdata_i[6:0];
    wire [4:0] rd     = instr_rdata_i[11:7];
    wire [2:0] funct3 = instr_rdata_i[14:12];
    wire [4:0] rs1    = instr_rdata_i[19:15];
    wire [4:0] rs2    = instr_rdata_i[24:20];
    wire [6:0] funct7 = instr_rdata_i[31:25];

    wire [31:0] rs1_data = (rs1 == 5'd0) ? 32'd0 : registers[rs1];
    wire [31:0] rs2_data = (rs2 == 5'd0) ? 32'd0 : registers[rs2];

    wire [31:0] imm_i = {{20{instr_rdata_i[31]}}, instr_rdata_i[31:20]};
    wire [31:0] imm_s = {{20{instr_rdata_i[31]}},
                         instr_rdata_i[31:25], instr_rdata_i[11:7]};
    wire [31:0] imm_b = {{19{instr_rdata_i[31]}},
                         instr_rdata_i[31], instr_rdata_i[7],
                         instr_rdata_i[30:25], instr_rdata_i[11:8], 1'b0};
    wire [31:0] imm_u = {instr_rdata_i[31:12], 12'b0};
    wire [31:0] imm_j = {{11{instr_rdata_i[31]}},
                         instr_rdata_i[31], instr_rdata_i[19:12],
                         instr_rdata_i[20], instr_rdata_i[30:21], 1'b0};

    reg [31:0] pc_d;
    reg [31:0] result;
    reg        reg_write;
    reg        illegal;
    reg        misaligned;
    reg        branch_taken;
    reg [31:0] load_shifted;

    integer i;

    assign instr_addr_o = pc_q;
    assign pc_o = pc_q;

    always @* begin
        pc_d          = pc_q + 32'd4;
        result        = 32'd0;
        reg_write     = 1'b0;
        illegal       = 1'b0;
        misaligned    = 1'b0;
        branch_taken  = 1'b0;
        load_shifted  = data_rdata_i;

        data_req_o    = 1'b0;
        data_we_o     = 1'b0;
        data_be_o     = 4'b0000;
        data_addr_o   = 32'd0;
        data_wdata_o  = 32'd0;

        case (opcode)
            7'b0110111: begin // LUI
                result = imm_u;
                reg_write = 1'b1;
            end

            7'b0010111: begin // AUIPC
                result = pc_q + imm_u;
                reg_write = 1'b1;
            end

            7'b1101111: begin // JAL
                result = pc_q + 32'd4;
                reg_write = 1'b1;
                pc_d = pc_q + imm_j;
                misaligned = |pc_d[1:0];
            end

            7'b1100111: begin // JALR
                if (funct3 == 3'b000) begin
                    result = pc_q + 32'd4;
                    reg_write = 1'b1;
                    pc_d = (rs1_data + imm_i) & 32'hffff_fffe;
                    misaligned = |pc_d[1:0];
                end else begin
                    illegal = 1'b1;
                end
            end

            7'b1100011: begin // BRANCH
                case (funct3)
                    3'b000: branch_taken = (rs1_data == rs2_data);
                    3'b001: branch_taken = (rs1_data != rs2_data);
                    3'b100: branch_taken = ($signed(rs1_data) < $signed(rs2_data));
                    3'b101: branch_taken = ($signed(rs1_data) >= $signed(rs2_data));
                    3'b110: branch_taken = (rs1_data < rs2_data);
                    3'b111: branch_taken = (rs1_data >= rs2_data);
                    default: illegal = 1'b1;
                endcase
                if (branch_taken) begin
                    pc_d = pc_q + imm_b;
                    misaligned = |pc_d[1:0];
                end
            end

            7'b0000011: begin // LOAD
                data_req_o  = 1'b1;
                data_addr_o = rs1_data + imm_i;
                load_shifted = data_rdata_i >> (8 * data_addr_o[1:0]);
                case (funct3)
                    3'b000: result = {{24{load_shifted[7]}}, load_shifted[7:0]};  // LB
                    3'b001: begin // LH
                        result = {{16{load_shifted[15]}}, load_shifted[15:0]};
                        misaligned = data_addr_o[0];
                    end
                    3'b010: begin // LW
                        result = data_rdata_i;
                        misaligned = |data_addr_o[1:0];
                    end
                    3'b100: result = {24'd0, load_shifted[7:0]};                 // LBU
                    3'b101: begin // LHU
                        result = {16'd0, load_shifted[15:0]};
                        misaligned = data_addr_o[0];
                    end
                    default: illegal = 1'b1;
                endcase
                reg_write = !illegal && !misaligned;
            end

            7'b0100011: begin // STORE
                data_req_o   = 1'b1;
                data_we_o    = 1'b1;
                data_addr_o  = rs1_data + imm_s;
                case (funct3)
                    3'b000: begin // SB
                        data_be_o = 4'b0001 << data_addr_o[1:0];
                        data_wdata_o = {4{rs2_data[7:0]}} << (8 * data_addr_o[1:0]);
                    end
                    3'b001: begin // SH
                        misaligned = data_addr_o[0];
                        data_be_o = 4'b0011 << data_addr_o[1:0];
                        data_wdata_o = {2{rs2_data[15:0]}} << (8 * data_addr_o[1:0]);
                    end
                    3'b010: begin // SW
                        misaligned = |data_addr_o[1:0];
                        data_be_o = 4'b1111;
                        data_wdata_o = rs2_data;
                    end
                    default: illegal = 1'b1;
                endcase
                if (illegal || misaligned) begin
                    data_req_o = 1'b0;
                    data_we_o = 1'b0;
                    data_be_o = 4'b0000;
                end
            end

            7'b0010011: begin // OP-IMM
                reg_write = 1'b1;
                case (funct3)
                    3'b000: result = rs1_data + imm_i;
                    3'b010: result = {31'd0, $signed(rs1_data) < $signed(imm_i)};
                    3'b011: result = {31'd0, rs1_data < imm_i};
                    3'b100: result = rs1_data ^ imm_i;
                    3'b110: result = rs1_data | imm_i;
                    3'b111: result = rs1_data & imm_i;
                    3'b001: begin
                        result = rs1_data << instr_rdata_i[24:20];
                        illegal = (funct7 != 7'b0000000);
                    end
                    3'b101: begin
                        if (funct7 == 7'b0000000)
                            result = rs1_data >> instr_rdata_i[24:20];
                        else if (funct7 == 7'b0100000)
                            result = $signed(rs1_data) >>> instr_rdata_i[24:20];
                        else
                            illegal = 1'b1;
                    end
                    default: illegal = 1'b1;
                endcase
                reg_write = reg_write && !illegal;
            end

            7'b0110011: begin // OP
                reg_write = 1'b1;
                case ({funct7, funct3})
                    10'b0000000_000: result = rs1_data + rs2_data;
                    10'b0100000_000: result = rs1_data - rs2_data;
                    10'b0000000_001: result = rs1_data << rs2_data[4:0];
                    10'b0000000_010: result = {31'd0, $signed(rs1_data) < $signed(rs2_data)};
                    10'b0000000_011: result = {31'd0, rs1_data < rs2_data};
                    10'b0000000_100: result = rs1_data ^ rs2_data;
                    10'b0000000_101: result = rs1_data >> rs2_data[4:0];
                    10'b0100000_101: result = $signed(rs1_data) >>> rs2_data[4:0];
                    10'b0000000_110: result = rs1_data | rs2_data;
                    10'b0000000_111: result = rs1_data & rs2_data;
                    default: illegal = 1'b1;
                endcase
                reg_write = reg_write && !illegal;
            end

            7'b0001111: begin // FENCE/FENCE.I: ordering is external to this core.
                if ((funct3 != 3'b000) && (funct3 != 3'b001))
                    illegal = 1'b1;
            end

            default: illegal = 1'b1;
        endcase

        if (illegal || misaligned) begin
            pc_d = pc_q;
            reg_write = 1'b0;
        end
    end

    always @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            pc_q <= RESET_VECTOR;
            trap_o <= 1'b0;
            for (i = 0; i < 32; i = i + 1)
                registers[i] <= 32'd0;
        end else begin
            pc_q <= pc_d;
            trap_o <= illegal || misaligned;
            if (reg_write && (rd != 5'd0))
                registers[rd] <= result;
            registers[0] <= 32'd0;
        end
    end

endmodule

`default_nettype wire

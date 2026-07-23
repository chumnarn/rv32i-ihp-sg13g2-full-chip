`default_nettype none

module chip_core #(
    parameter integer NUM_INPUT_PADS  = 10,
    parameter integer NUM_OUTPUT_PADS = 8,
    parameter integer NUM_BIDIR_PADS  = 8,
    parameter integer NUM_ANALOG_PADS = 8,
    parameter integer MEM_WORDS       = 32
) (
    input  wire                         clk,
    input  wire                         rst_n,
    input  wire [NUM_INPUT_PADS-1:0]    input_in,
    output wire [NUM_OUTPUT_PADS-1:0]   output_out,
    input  wire [NUM_BIDIR_PADS-1:0]    bidir_in,
    output wire [NUM_BIDIR_PADS-1:0]    bidir_out,
    output wire [NUM_BIDIR_PADS-1:0]    bidir_oe,
    inout  wire [NUM_ANALOG_PADS-1:0]   analog
);

    // Loader interface:
    // input_in[0]   load_mode (1 = hold CPU reset and enable loader)
    // input_in[1]   memory select (0 = instruction, 1 = data)
    // input_in[2]   write strobe; one write occurs on each rising edge
    // input_in[9:3] byte address
    // bidir pads    write data while loading, read data otherwise
    wire       load_mode   = input_in[0];
    wire       load_dmem   = input_in[1];
    wire       load_write  = input_in[2];
    wire [6:0] load_addr   = input_in[9:3];

    reg [31:0] instruction_memory [0:MEM_WORDS-1];
    reg [31:0] data_memory [0:MEM_WORDS-1];

    wire [31:0] instr_addr;
    wire [31:0] instr_rdata;
    wire        data_req;
    wire        data_we;
    wire [3:0]  data_be;
    wire [31:0] data_addr;
    wire [31:0] data_wdata;
    wire [31:0] data_rdata;
    wire [31:0] pc;
    wire        trap;

    wire [4:0] loader_word_index = load_addr[6:2];
    wire [1:0] loader_byte_index = load_addr[1:0];
    wire [31:0] loader_word = load_dmem
        ? data_memory[loader_word_index]
        : instruction_memory[loader_word_index];
    wire [7:0] loader_rdata = loader_word >> (8 * loader_byte_index);

    assign instr_rdata = instruction_memory[instr_addr[6:2]];
    assign data_rdata = data_memory[data_addr[6:2]];

    // During a loader write the host drives the pads. At all other times the
    // chip drives the addressed byte, allowing program/data readback.
    assign bidir_oe  = {NUM_BIDIR_PADS{~load_mode | ~load_write}};
    assign bidir_out = loader_rdata;

    // output[7] trap, output[6] load mode, output[5:0] PC word index.
    assign output_out = {trap, load_mode, pc[7:2]};

    // Analog pads are reserved for future mixed-signal peripherals.
    wire _unused_analog = &analog;
    wire _unused = _unused_analog;

    rv32i_core cpu (
        .clk_i         (clk),
        .rst_ni        (rst_n & ~load_mode),
        .instr_addr_o  (instr_addr),
        .instr_rdata_i (instr_rdata),
        .data_req_o    (data_req),
        .data_we_o     (data_we),
        .data_be_o     (data_be),
        .data_addr_o   (data_addr),
        .data_wdata_o  (data_wdata),
        .data_rdata_i  (data_rdata),
        .pc_o          (pc),
        .trap_o        (trap)
    );

    always @(posedge clk) begin
        if (load_mode && load_write) begin
            if (load_dmem) begin
                case (loader_byte_index)
                    2'd0: data_memory[loader_word_index][7:0]   <= bidir_in;
                    2'd1: data_memory[loader_word_index][15:8]  <= bidir_in;
                    2'd2: data_memory[loader_word_index][23:16] <= bidir_in;
                    2'd3: data_memory[loader_word_index][31:24] <= bidir_in;
                endcase
            end else begin
                case (loader_byte_index)
                    2'd0: instruction_memory[loader_word_index][7:0]   <= bidir_in;
                    2'd1: instruction_memory[loader_word_index][15:8]  <= bidir_in;
                    2'd2: instruction_memory[loader_word_index][23:16] <= bidir_in;
                    2'd3: instruction_memory[loader_word_index][31:24] <= bidir_in;
                endcase
            end
        end

        if (!load_mode && data_req && data_we) begin
            if (data_be[0]) data_memory[data_addr[6:2]][7:0]   <= data_wdata[7:0];
            if (data_be[1]) data_memory[data_addr[6:2]][15:8]  <= data_wdata[15:8];
            if (data_be[2]) data_memory[data_addr[6:2]][23:16] <= data_wdata[23:16];
            if (data_be[3]) data_memory[data_addr[6:2]][31:24] <= data_wdata[31:24];
        end
    end

endmodule

`default_nettype wire

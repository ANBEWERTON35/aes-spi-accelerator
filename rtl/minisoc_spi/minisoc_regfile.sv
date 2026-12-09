`timescale 1ns / 1ps

module minisoc_regfile #(
    parameter logic [31:0] IP_VERSION = 32'h0001_0000
)(
    input  logic         clk,
    input  logic         rst_n,

    // Interface vinda do minisoc_spi
    input  logic         valid_i,
    input  logic         rwb_i,        // 0 = Write, 1 = Read
    input  logic [5:0]   addr_i,
    input  logic [31:0]  wdata_i,
    output logic [31:0]  rdata_o,

    // Controle e Status do PLL
    output logic         pll_enable_o,
    output logic [1:0]   pll_div_sel_o,
    input  logic         pll_locked_i,

    // Controle e Configuração do AES
    output logic [127:0] aes_key_o,
    output logic [127:0] aes_iv_o,
    output logic [63:0]  aes_counter_o,
    output logic [31:0]  aes_num_blocks_o,
    output logic         aes_start_o,   // Write-one-pulse (1 ciclo de clk)
    output logic [2:0]   aes_mode_o,
    output logic         aes_decrypt_o,

    // Status vindo do AES
    input  logic         aes_busy_i,
    input  logic         aes_done_i,
    input  logic         aes_error_i,
    input  logic [8:0]   aes_blocks_done_i
);

    // Mapa de Endereços (0x00 .. 0x0F e 0x3F)
    localparam logic [5:0] ADDR_KEY0           = 6'h00;
    localparam logic [5:0] ADDR_KEY1           = 6'h01;
    localparam logic [5:0] ADDR_KEY2           = 6'h02;
    localparam logic [5:0] ADDR_KEY3           = 6'h03;
    localparam logic [5:0] ADDR_IV0            = 6'h04;
    localparam logic [5:0] ADDR_IV1            = 6'h05;
    localparam logic [5:0] ADDR_IV2            = 6'h06;
    localparam logic [5:0] ADDR_IV3            = 6'h07;
    localparam logic [5:0] ADDR_COUNTER_HI     = 6'h08;
    localparam logic [5:0] ADDR_COUNTER_LO     = 6'h09;
    localparam logic [5:0] ADDR_NUM_BLOCKS     = 6'h0A;
    localparam logic [5:0] ADDR_AES_CONTROL    = 6'h0B;
    localparam logic [5:0] ADDR_AES_STATUS     = 6'h0C;
    localparam logic [5:0] ADDR_VERSION        = 6'h0D;
    localparam logic [5:0] ADDR_SYSTEM_CONTROL = 6'h0E;
    localparam logic [5:0] ADDR_SYSTEM_STATUS  = 6'h0F;
    localparam logic [5:0] ADDR_NOP            = 6'h3F;

    logic [31:0] key_reg [0:3];
    logic [31:0] iv_reg  [0:3];
    logic [31:0] counter_hi_reg;
    logic [31:0] counter_lo_reg;
    logic [31:0] num_blocks_reg;
    logic [2:0]  aes_mode_reg;
    logic        aes_decrypt_reg;
    logic        aes_start_pulse;
    logic        pll_enable_reg;
    logic [1:0]  pll_div_sel_reg;

    wire [31:0] aes_status_ro    = {20'd0, aes_blocks_done_i, aes_error_i, aes_done_i, aes_busy_i};
    wire [31:0] system_status_ro = {31'd0, pll_locked_i};

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            key_reg[0]      <= 32'd0;
            key_reg[1]      <= 32'd0;
            key_reg[2]      <= 32'd0;
            key_reg[3]      <= 32'd0;
            iv_reg[0]       <= 32'd0;
            iv_reg[1]       <= 32'd0;
            iv_reg[2]       <= 32'd0;
            iv_reg[3]       <= 32'd0;
            counter_hi_reg  <= 32'd0;
            counter_lo_reg  <= 32'd0;
            num_blocks_reg  <= 32'd0;
            aes_mode_reg    <= 3'd0;
            aes_decrypt_reg <= 1'b0;
            aes_start_pulse <= 1'b0;
            pll_enable_reg  <= 1'b0;
            pll_div_sel_reg <= 2'b00;
        end else begin
            // Write-one-pulse para AES_CONTROL.START
            aes_start_pulse <= 1'b0;

            if (valid_i && !rwb_i) begin
                case (addr_i)
                    ADDR_KEY0:       key_reg[0]     <= wdata_i;
                    ADDR_KEY1:       key_reg[1]     <= wdata_i;
                    ADDR_KEY2:       key_reg[2]     <= wdata_i;
                    ADDR_KEY3:       key_reg[3]     <= wdata_i;
                    ADDR_IV0:        iv_reg[0]      <= wdata_i;
                    ADDR_IV1:        iv_reg[1]      <= wdata_i;
                    ADDR_IV2:        iv_reg[2]      <= wdata_i;
                    ADDR_IV3:        iv_reg[3]      <= wdata_i;
                    ADDR_COUNTER_HI: counter_hi_reg <= wdata_i;
                    ADDR_COUNTER_LO: counter_lo_reg <= wdata_i;
                    ADDR_NUM_BLOCKS: num_blocks_reg <= wdata_i;

                    ADDR_AES_CONTROL: begin
                        aes_start_pulse <= wdata_i[0];
                        aes_mode_reg    <= wdata_i[3:1];
                        aes_decrypt_reg <= wdata_i[4];
                    end

                    ADDR_SYSTEM_CONTROL: begin
                        pll_enable_reg  <= wdata_i[0];
                        pll_div_sel_reg <= wdata_i[2:1];
                    end

                    // Registradores RO (AES_STATUS, VERSION, SYSTEM_STATUS) e NOP ignoram escritas
                    default: ;
                endcase
            end
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rdata_o <= 32'd0;
        end else if (valid_i && rwb_i) begin
            case (addr_i)
                ADDR_KEY0:           rdata_o <= key_reg[0];
                ADDR_KEY1:           rdata_o <= key_reg[1];
                ADDR_KEY2:           rdata_o <= key_reg[2];
                ADDR_KEY3:           rdata_o <= key_reg[3];
                ADDR_IV0:            rdata_o <= iv_reg[0];
                ADDR_IV1:            rdata_o <= iv_reg[1];
                ADDR_IV2:            rdata_o <= iv_reg[2];
                ADDR_IV3:            rdata_o <= iv_reg[3];
                ADDR_COUNTER_HI:     rdata_o <= counter_hi_reg;
                ADDR_COUNTER_LO:     rdata_o <= counter_lo_reg;
                ADDR_NUM_BLOCKS:     rdata_o <= num_blocks_reg;
                ADDR_AES_CONTROL:    rdata_o <= {27'd0, aes_decrypt_reg, aes_mode_reg, 1'b0};
                ADDR_AES_STATUS:     rdata_o <= aes_status_ro;
                ADDR_VERSION:        rdata_o <= IP_VERSION;
                ADDR_SYSTEM_CONTROL: rdata_o <= {29'd0, pll_div_sel_reg, pll_enable_reg};
                ADDR_SYSTEM_STATUS:  rdata_o <= system_status_ro;
                ADDR_NOP:            rdata_o <= rdata_o;
                default:             rdata_o <= 32'd0;
            endcase
        end
    end

    assign aes_key_o        = {key_reg[0], key_reg[1], key_reg[2], key_reg[3]};
    assign aes_iv_o         = {iv_reg[0],  iv_reg[1],  iv_reg[2],  iv_reg[3]};
    assign aes_counter_o    = {counter_hi_reg, counter_lo_reg};
    assign aes_num_blocks_o = num_blocks_reg;
    assign aes_start_o      = aes_start_pulse;
    assign aes_mode_o       = aes_mode_reg;
    assign aes_decrypt_o    = aes_decrypt_reg;
    assign pll_enable_o     = pll_enable_reg;
    assign pll_div_sel_o    = pll_div_sel_reg;

endmodule
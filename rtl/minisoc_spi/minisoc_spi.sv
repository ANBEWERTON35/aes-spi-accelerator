`timescale 1ns / 1ps

module minisoc_spi (
    // Domínio Always-On (2 GHz)
    input  logic        clk,
    input  logic        rst_n,

    // Interface SPI Externa (Mode 0, <= 25 MHz)
    input  logic        spi_sclk,
    input  logic        spi_cs_n,
    input  logic        spi_mosi,
    output logic        spi_miso,

    // Interface com o Banco de Registradores (Domínio clk)
    output logic        reg_valid_o,
    output logic        reg_rwb_o,     // 0 = Write, 1 = Read
    output logic [5:0]  reg_addr_o,
    output logic [31:0] reg_wdata_o,
    input  logic [31:0] reg_rdata_i
);

    // -------------------------------------------------------------------------
    // Domínio spi_sclk: Shift Register de 40 bits (Mode 0, MSB-first)
    // Frame: [39] RWb | [38:33] ADDR[5:0] | [32] RSV | [31:0] DATA[31:0]
    // -------------------------------------------------------------------------
    logic [5:0]  bit_cnt;
    logic [38:0] rx_shift_reg;
    logic [39:0] tx_shift_reg;

    logic        req_toggle_sclk;
    logic        latched_rwb;
    logic [5:0]  latched_addr;
    logic [31:0] latched_wdata;

    wire [39:0] rx_frame_next = {rx_shift_reg, spi_mosi};

    // Amostragem de MOSI na borda de subida de spi_sclk
    always_ff @(posedge spi_sclk or posedge spi_cs_n) begin
        if (spi_cs_n) begin
            bit_cnt      <= 6'd0;
            rx_shift_reg <= 39'd0;
        end else begin
            if (bit_cnt == 6'd39) begin
                bit_cnt       <= 6'd0;
                rx_shift_reg  <= 39'd0;
                latched_rwb   <= rx_frame_next[39];
                latched_addr  <= rx_frame_next[38:33];
                latched_wdata <= rx_frame_next[31:0];
            end else begin
                bit_cnt      <= bit_cnt + 6'd1;
                rx_shift_reg <= rx_frame_next[38:0];
            end
        end
    end

    // Toggle no final do 40º bit (resetado apenas pelo rst_n global)
    always_ff @(posedge spi_sclk or negedge rst_n) begin
        if (!rst_n) begin
            req_toggle_sclk <= 1'b0;
        end else if (!spi_cs_n && (bit_cnt == 6'd39)) begin
            req_toggle_sclk <= ~req_toggle_sclk;
        end
    end

    // Atualização de MISO na borda de descida de spi_sclk
    always_ff @(negedge spi_sclk or posedge spi_cs_n) begin
        if (spi_cs_n) begin
            tx_shift_reg <= {8'h00, reg_rdata_i};
        end else begin
            tx_shift_reg <= {tx_shift_reg[38:0], 1'b0};
        end
    end

    assign spi_miso = tx_shift_reg[39];

    // -------------------------------------------------------------------------
    // Travessia CDC (spi_sclk -> clk): Sincronizador 2-FF + Detector de Borda
    // -------------------------------------------------------------------------
    logic sync_ff1;
    logic sync_ff2;
    logic sync_ff3;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sync_ff1 <= 1'b0;
            sync_ff2 <= 1'b0;
            sync_ff3 <= 1'b0;
        end else begin
            sync_ff1 <= req_toggle_sclk;
            sync_ff2 <= sync_ff1;
            sync_ff3 <= sync_ff2;
        end
    end

    wire cdc_pulse = sync_ff2 ^ sync_ff3;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            reg_valid_o <= 1'b0;
            reg_rwb_o   <= 1'b0;
            reg_addr_o  <= 6'd0;
            reg_wdata_o <= 32'd0;
        end else begin
            reg_valid_o <= cdc_pulse;
            if (cdc_pulse) begin
                reg_rwb_o   <= latched_rwb;
                reg_addr_o  <= latched_addr;
                reg_wdata_o <= latched_wdata;
            end
        end
    end

endmodule
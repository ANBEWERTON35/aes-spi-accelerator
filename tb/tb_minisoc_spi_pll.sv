`timescale 1ns / 1ps

module tb_minisoc_spi_pll;

    // Clocks e Reset
    logic clk;       // 2 GHz -> T = 0.5 ns (500 ps)
    logic rst_n;
    logic spi_sclk;  // 25 MHz -> T = 40 ns
    logic spi_cs_n;
    logic spi_mosi;
    logic spi_miso;

    // Interconexao SPI <-> Regfile
    logic        reg_valid;
    logic        reg_rwb;
    logic [5:0]  reg_addr;
    logic [31:0] reg_wdata;
    logic [31:0] reg_rdata;

    // Interconexao Regfile <-> PLL Mock
    logic        pll_enable;
    logic [1:0]  pll_div_sel;
    logic        pll_locked;
    logic        sys_clk;

    // Sinais do AES conectados ao Regfile
    logic [127:0] aes_key;
    logic [127:0] aes_iv;
    logic [63:0]  aes_counter;
    logic [31:0]  aes_num_blocks;
    logic         aes_start;
    logic [2:0]   aes_mode;
    logic         aes_decrypt;

    logic         aes_busy;
    logic         aes_done;
    logic         aes_error;
    logic [8:0]   aes_blocks_done;

    // Instancias DUT
    minisoc_spi u_spi (
        .clk         (clk),
        .rst_n       (rst_n),
        .spi_sclk    (spi_sclk),
        .spi_cs_n    (spi_cs_n),
        .spi_mosi    (spi_mosi),
        .spi_miso    (spi_miso),
        .reg_valid_o (reg_valid),
        .reg_rwb_o   (reg_rwb),
        .reg_addr_o  (reg_addr),
        .reg_wdata_o (reg_wdata),
        .reg_rdata_i (reg_rdata)
    );

    minisoc_regfile #(
        .IP_VERSION(32'h2026_0005)
    ) u_regfile (
        .clk               (clk),
        .rst_n             (rst_n),
        .valid_i           (reg_valid),
        .rwb_i             (reg_rwb),
        .addr_i            (reg_addr),
        .wdata_i           (reg_wdata),
        .rdata_o           (reg_rdata),
        .pll_enable_o      (pll_enable),
        .pll_div_sel_o     (pll_div_sel),
        .pll_locked_i      (pll_locked),
        .aes_key_o         (aes_key),
        .aes_iv_o          (aes_iv),
        .aes_counter_o     (aes_counter),
        .aes_num_blocks_o  (aes_num_blocks),
        .aes_start_o       (aes_start),
        .aes_mode_o        (aes_mode),
        .aes_decrypt_o     (aes_decrypt),
        .aes_busy_i        (aes_busy),
        .aes_done_i        (aes_done),
        .aes_error_i       (aes_error),
        .aes_blocks_done_i (aes_blocks_done)
    );

    minisoc_pll_mock u_pll (
        .clk       (clk),
        .rst_n     (rst_n),
        .enable_i  (pll_enable),
        .div_sel_i (pll_div_sel),
        .o_locked  (pll_locked),
        .sys_clk   (sys_clk)
    );

    // Geracao de Clock de Referencia (2 GHz -> meio periodo = 0.25 ns)
    initial clk = 1'b0;
    always #0.25 clk = ~clk;

    // Task: Transacao SPI de 40 bits (Mode 0, MSB-first)
    task automatic spi_transfer(
        input  logic        rwb,
        input  logic [5:0]  addr,
        input  logic [31:0] wdata,
        output logic [31:0] rdata
    );
        logic [39:0] tx_frame;
        logic [39:0] rx_frame;
        int i;

        tx_frame = {rwb, addr, 1'b0, wdata};
        rx_frame = 40'd0;

        spi_sclk = 1'b0;
        spi_mosi = tx_frame[39];
        #10;
        spi_cs_n = 1'b0;
        #10;

        for (i = 39; i >= 0; i--) begin
            spi_mosi = tx_frame[i];
            #20;
            spi_sclk    = 1'b1; // Borda de subida: escravo amostra MOSI, mestre amostra MISO
            rx_frame[i] = spi_miso;
            #20;
            spi_sclk    = 1'b0; // Borda de descida: escravo atualiza MISO
        end

        #10;
        spi_cs_n = 1'b1;
        spi_mosi = 1'b0;
        #40; // Aguarda propagacao CDC (spi_sclk -> clk 2 GHz)

        rdata = rx_frame[31:0];
    endtask

    // Task: Escrita SPI em 1 transacao
    task automatic spi_write(input logic [5:0] addr, input logic [31:0] data);
        logic [31:0] dummy;
        spi_transfer(1'b0, addr, data, dummy);
    endtask

    // Task: Leitura SPI em 2 transacoes (1a seleciona endereco, 2a usa NOP 0x3F)
    task automatic spi_read(input logic [5:0] addr, output logic [31:0] data);
        logic [31:0] dummy;
        spi_transfer(1'b1, addr,  32'h0000_0000, dummy);
        spi_transfer(1'b1, 6'h3F, 32'h0000_0000, data);
    endtask

    // Monitor de pulso unico de AES_CONTROL.START
    int start_pulse_count;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            start_pulse_count <= 0;
        else if (aes_start)
            start_pulse_count <= start_pulse_count + 1;
    end

    // Procedimento Principal de Teste
    int errors = 0;
    logic [31:0] rd_val;
    logic [31:0] exp_val;
    logic [5:0]  addr_idx;
    logic [2:0]  div_idx;
    realtime t1, t2, measured_period;
    realtime expected_period;

    initial begin
        spi_sclk        = 1'b0;
        spi_cs_n        = 1'b1;
        spi_mosi        = 1'b0;
        rst_n           = 1'b0;
        aes_busy        = 1'b1;
        aes_done        = 1'b0;
        aes_error       = 1'b0;
        aes_blocks_done = 9'd7;

        #20;
        rst_n = 1'b1;
        #20;

        $display("=== [1/4] Verificando estado inicial do PLL (desabilitado) ===");
        if (pll_locked !== 1'b0 || sys_clk !== 1'b0) begin
            $error("FALHA: PLL deveria iniciar destravado e com sys_clk em 0.");
            errors++;
        end

        $display("=== [2/4] Teste R/W em todos os registradores configuraveis ===");
        for (addr_idx = 6'd0; addr_idx <= 6'd10; addr_idx = addr_idx + 6'd1) begin
            exp_val = 32'hA5A5_0000 | ({26'd0, addr_idx} << 8) | (8'hFF - {2'd0, addr_idx});
            spi_write(addr_idx, exp_val);
            spi_read(addr_idx, rd_val);
            if (rd_val !== exp_val) begin
                $error("FALHA Addr 0x%02h: esperado 0x%08h, lido 0x%08h", addr_idx, exp_val, rd_val);
                errors++;
            end
        end

        // Teste AES_CONTROL (START = 1 -> Write-One-Pulse, MODE = 3'b010, DECRYPT = 1)
        spi_write(6'h0B, 32'h0000_0015);
        spi_read(6'h0B, rd_val);
        if (rd_val !== 32'h0000_0014 || start_pulse_count !== 1) begin
            $error("FALHA AES_CONTROL START pulse: rdata=0x%08h, pulses=%0d", rd_val, start_pulse_count);
            errors++;
        end

        $display("=== [3/4] Teste de protecao contra escrita nos registradores RO ===");
        spi_write(6'h0C, 32'hFFFF_FFFF); // AES_STATUS
        spi_read(6'h0C, rd_val);
        if (rd_val !== {20'd0, 9'd7, 1'b0, 1'b0, 1'b1}) begin
            $error("FALHA AES_STATUS alterado por escrita: 0x%08h", rd_val);
            errors++;
        end

        spi_write(6'h0D, 32'hDEAD_BEEF); // VERSION
        spi_read(6'h0D, rd_val);
        if (rd_val !== 32'h2026_0005) begin
            $error("FALHA VERSION alterado por escrita: 0x%08h", rd_val);
            errors++;
        end

        spi_write(6'h0F, 32'hFFFF_FFFF); // SYSTEM_STATUS
        spi_read(6'h0F, rd_val);
        if (rd_val !== 32'h0000_0000) begin
            $error("FALHA SYSTEM_STATUS alterado por escrita: 0x%08h", rd_val);
            errors++;
        end

        $display("=== [4/4] Teste do PLL nos 4 divisores (/1, /2, /4, /8) - Passos 8 e 9 ===");
        for (div_idx = 3'd0; div_idx < 3'd4; div_idx = div_idx + 3'd1) begin
            // Desabilita PLL antes de reconfigurar divisor
            spi_write(6'h0E, 32'h0000_0000);
            #10;
            if (pll_locked !== 1'b0 || sys_clk !== 1'b0) begin
                $error("FALHA ao desabilitar PLL antes do divisor %0d", div_idx);
                errors++;
            end

            // Passo 8: Habilita PLL com PLL_DIV_SEL = div_idx[1:0]
            spi_write(6'h0E, {29'd0, div_idx[1:0], 1'b1});

            // Passo 9: Polling em SYSTEM_STATUS ate PLL_LOCKED == 1
            rd_val = 32'd0;
            while (rd_val[0] !== 1'b1) begin
                spi_read(6'h0F, rd_val);
            end

            // Mede periodo de sys_clk apos travamento
            @(posedge sys_clk);
            t1 = $realtime;
            @(posedge sys_clk);
            t2 = $realtime;
            measured_period = t2 - t1;
            expected_period = 0.5 * (1 << div_idx);

            $display("Divisor /%0d: PLL_LOCKED=1 | Periodo medido = %0.2f ns (esperado = %0.2f ns)",
                     (1 << div_idx), measured_period, expected_period);

            if ((measured_period - expected_period) > 0.05 || (expected_period - measured_period) > 0.05) begin
                $error("FALHA frequencia sys_clk no divisor /%0d", (1 << div_idx));
                errors++;
            end
        end

        if (errors == 0)
            $display("\n[SUCESSO] Todos os testes da Semana 5 passaram com 0 erros!");
        else
            $display("\n[FALHA] Total de erros encontrados: %0d", errors);

        $finish;
    end

endmodule
`timescale 1ns/1ps

module tb_semana_06;

    // Clocks e Reset
    logic sys_clk = 0;
    logic mem_clk = 0;
    logic sys_rst_n = 0;

    always #2.5 sys_clk = ~sys_clk; // 200 MHz
    always #5.0 mem_clk = ~mem_clk; // 100 MHz

    // Sinais de Controle e Memória
    logic         mem_sel_aes;
    logic [9:0]   ext_addr;
    logic         ext_wr_en;
    logic [31:0]  ext_wdata;
    logic [31:0]  ext_rdata;

    logic [9:0]   aes_addr;
    logic         aes_wr_en;
    logic [31:0]  aes_wdata;
    logic [31:0]  aes_rdata;

    logic         start;
    logic [2:0]   mode;
    logic         decrypt;
    logic [8:0]   num_blocks;
    logic [127:0] key;
    logic [127:0] iv;
    logic [127:0] counter_init;

    logic         busy;
    logic         done;
    logic         error;
    logic [8:0]   blocks_done;

    // Instâncias DUT
    minisoc_memory u_mem (
        .mem_sel_aes (mem_sel_aes),
        .mem_clk     (mem_clk),
        .mem_i_addr  (ext_addr),
        .mem_i_wr_en (ext_wr_en),
        .mem_i_data  (ext_wdata),
        .mem_o_data  (ext_rdata),
        .aes_clk     (sys_clk),
        .aes_addr    (aes_addr),
        .aes_wr_en   (aes_wr_en),
        .aes_wdata   (aes_wdata),
        .aes_rdata   (aes_rdata)
    );

    minisoc_aes_top u_aes (
        .sys_clk      (sys_clk),
        .sys_rst_n    (sys_rst_n),
        .start        (start),
        .mode         (mode),
        .decrypt      (decrypt),
        .num_blocks   (num_blocks),
        .key          (key),
        .iv           (iv),
        .counter_init (counter_init),
        .busy         (busy),
        .done         (done),
        .error        (error),
        .blocks_done  (blocks_done),
        .mem_addr     (aes_addr),
        .mem_wr_en    (aes_wr_en),
        .mem_wdata    (aes_wdata),
        .mem_rdata    (aes_rdata)
    );

    // Memória auxiliar para ler o arquivo .hex de vetores
    logic [31:0] vec_mem [0:40000];
    integer ptr = 0;

    // Task: Escrever palavra via interface MEMORY DATA
    task ext_write_word(input [9:0] addr, input [31:0] data);
        begin
            @(negedge mem_clk);
            ext_addr  = addr;
            ext_wdata = data;
            ext_wr_en = 1'b1;
            @(posedge mem_clk);
            #1;
            ext_wr_en = 1'b0;
        end
    endtask

    // Task: Ler palavra via interface MEMORY DATA
    task ext_read_word(input [9:0] addr, output [31:0] data);
        begin
            @(negedge mem_clk);
            ext_addr  = addr;
            ext_wr_en = 1'b0;
            @(posedge mem_clk);
            #1;
            data = ext_rdata;
        end
    endtask

    // Task: Executar um caso de teste completo
    task run_vector_case(input string label);
        integer m_code, dec_flag, nb, w_total, i;
        logic [31:0] got_word, exp_word;
        begin
            m_code   = vec_mem[ptr]; ptr++;
            dec_flag = vec_mem[ptr]; ptr++;
            nb       = vec_mem[ptr]; ptr++;
            w_total  = nb * 4;

            // 1. Posse externa: carrega dados na SRAM
            mem_sel_aes = 1'b0;
            for (i = 0; i < w_total; i++) begin
                ext_write_word(i[9:0], vec_mem[ptr + i]);
            end
            ptr = ptr + w_total;

            // 2. Transfere posse para o AES e dispara START
            @(posedge sys_clk);
            mem_sel_aes = 1'b1;
            mode        = m_code[2:0];
            decrypt     = dec_flag[0];
            num_blocks  = nb[8:0];

            @(posedge sys_clk);
            start = 1'b1;
            @(posedge sys_clk);
            start = 1'b0;

            // 3. Aguarda conclusão
            wait (done === 1'b1);
            if (error !== 1'b0 || busy !== 1'b0 || blocks_done !== nb[8:0]) begin
                $error("[%s] Status inválido ao finalizar: error=%b busy=%b blocks_done=%0d",
                       label, error, busy, blocks_done);
            end

            // Verifica comportamento sticky do DONE por 5 ciclos
            repeat (5) @(posedge sys_clk);
            if (done !== 1'b1) begin
                $error("[%s] Falha: DONE não manteve comportamento sticky!", label);
            end

            // 4. Devolve posse para interface externa e confere resultado in-place
            mem_sel_aes = 1'b0;
            for (i = 0; i < w_total; i++) begin
                ext_read_word(i[9:0], got_word);
                exp_word = vec_mem[ptr + i];
                if (got_word !== exp_word) begin
                    $error("[%s] Mismatch palavra %0d: Esperado %08h, Obtido %08h",
                           label, i, exp_word, got_word);
                    $finish;
                end
            end
            ptr = ptr + w_total;
            $display("PASS: %s (%0d blocos)", label, nb);
        end
    endtask

    // Task: Testar configurações inválidas
    task check_invalid_cfg(input [2:0] bad_mode, input [8:0] bad_nb, input string desc);
        begin
            @(posedge sys_clk);
            mode       = bad_mode;
            num_blocks = bad_nb;
            start      = 1'b1;
            @(posedge sys_clk);
            start      = 1'b0;
            @(posedge sys_clk);
            if (error !== 1'b1 || busy !== 1'b0 || done !== 1'b0) begin
                $error("Falha na detecção de erro (%s): error=%b busy=%b done=%b",
                       desc, error, busy, done);
            end else begin
                $display("PASS (Erro esperado detectado): %s", desc);
            end
        end
    endtask

    initial begin
        // Inicialização
        mem_sel_aes  = 1'b0;
        ext_addr     = 10'd0;
        ext_wr_en    = 1'b0;
        ext_wdata    = 32'd0;
        start        = 1'b0;
        key          = 128'h2b7e151628aed2a6abf7158809cf4f3c;
        iv           = 128'h000102030405060708090a0b0c0d0e0f;
        counter_init = 128'hf0f1f2f3f4f5f6f7f8f9fafbfcfdfeff;

        $readmemh("tb/vectors/vectors_s6.hex", vec_mem);

        repeat (5) @(posedge sys_clk);
        sys_rst_n = 1'b1;
        repeat (2) @(posedge sys_clk);

        // Executa os 18 casos (3 modos x 2 sentidos x {1, 2, 256} blocos)
        run_vector_case("ECB Encrypt 1");
        run_vector_case("ECB Decrypt 1");
        run_vector_case("ECB Encrypt 2");
        run_vector_case("ECB Decrypt 2");
        run_vector_case("ECB Encrypt 256");
        run_vector_case("ECB Decrypt 256");

        run_vector_case("CBC Encrypt 1");
        run_vector_case("CBC Decrypt 1");
        run_vector_case("CBC Encrypt 2");
        run_vector_case("CBC Decrypt 2");
        run_vector_case("CBC Encrypt 256");
        run_vector_case("CBC Decrypt 256");

        run_vector_case("CTR Encrypt 1");
        run_vector_case("CTR Decrypt 1");
        run_vector_case("CTR Encrypt 2");
        run_vector_case("CTR Decrypt 2");
        run_vector_case("CTR Encrypt 256");
        run_vector_case("CTR Decrypt 256");

        // Testes de configurações inválidas
        check_invalid_cfg(3'b000, 9'd0,   "NUM_BLOCKS = 0");
        check_invalid_cfg(3'b000, 9'd257, "NUM_BLOCKS = 257");
        check_invalid_cfg(3'b110, 9'd1,   "MODE reservado 3'b110");
        check_invalid_cfg(3'b111, 9'd4,   "MODE reservado 3'b111");

        $display("Todos os testes da Semana 6 concluidos com sucesso!");
        $finish;
    end

endmodule
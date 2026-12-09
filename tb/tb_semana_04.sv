`timescale 1ns/1ps

module tb_semana_04;

    logic         clk;
    logic         rst_n;

    // Sinais de controle da expansão de chave
    logic         ke_start;
    logic [127:0] key_in;
    logic         ke_busy;
    logic         ke_done;

    // Sinais de controle do datapath
    logic         dp_start;
    logic         decrypt;
    logic [127:0] data_in;
    logic [127:0] data_out;
    logic         dp_busy;
    logic         dp_done;

    // Interconexão de round key entre key_exp e datapath
    logic [3:0]   rk_idx;
    logic [127:0] round_key;

    // Geração de clock (100 MHz -> período 10 ns)
    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Instância da Expansão de Chave
    minisoc_aes_key_exp u_key_exp (
        .clk       (clk),
        .rst_n     (rst_n),
        .start     (ke_start),
        .key_in    (key_in),
        .round_idx (rk_idx),
        .round_key (round_key),
        .busy      (ke_busy),
        .done      (ke_done)
    );

    // Instância do Datapath AES-128
    minisoc_aes_dp u_dp (
        .clk       (clk),
        .rst_n     (rst_n),
        .start     (dp_start),
        .decrypt   (decrypt),
        .data_in   (data_in),
        .round_key (round_key),
        .rk_idx    (rk_idx),
        .data_out  (data_out),
        .busy      (dp_busy),
        .done      (dp_done)
    );

    // Task auxiliar para expandir uma chave e aguardar done
    task automatic run_key_expansion(input logic [127:0] k);
        begin
            @(posedge clk);
            key_in   <= k;
            ke_start <= 1'b1;
            @(posedge clk);
            ke_start <= 1'b0;
            wait (ke_done === 1'b1);
            @(posedge clk);
        end
    endtask

    // Task auxiliar para cifrar ou decifrar um bloco de 128 bits
    task automatic run_aes_block(
        input  logic         is_dec,
        input  logic [127:0] din,
        output logic [127:0] dout
    );
        begin
            @(posedge clk);
            decrypt  <= is_dec;
            data_in  <= din;
            dp_start <= 1'b1;
            @(posedge clk);
            dp_start <= 1'b0;
            wait (dp_done === 1'b1);
            dout = data_out;
            @(posedge clk);
        end
    endtask

    // Vetores oficiais FIPS-197
    localparam logic [127:0] KEY_C1 = 128'h000102030405060708090a0b0c0d0e0f;
    localparam logic [127:0] PT_C1  = 128'h00112233445566778899aabbccddeeff;
    localparam logic [127:0] CT_C1  = 128'h69c4e0d86a7b0430d8cdb78070b4c55a;

    localparam logic [127:0] KEY_B  = 128'h2b7e151628aed2a6abf7158809cf4f3c;
    localparam logic [127:0] PT_B   = 128'h3243f6a8885a308d313198a2e0370734;
    localparam logic [127:0] CT_B   = 128'h3925841d02dc09fbdc118597196a0b32;

    logic [127:0] res_block;

    initial begin
        // Inicialização
        rst_n    = 1'b0;
        ke_start = 1'b0;
        dp_start = 1'b0;
        decrypt  = 1'b0;
        key_in   = 128'h0;
        data_in  = 128'h0;

        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        $display("=========================================================");
        $display(" INICIANDO VERIFICACAO SEMANA 04 - FIPS-197 (AES-128)");
        $display("=========================================================");

        // ---------------------------------------------------------------------
        // TESTE 1: FIPS-197 Apendice C.1 (Cifragem e Decifragem)
        // ---------------------------------------------------------------------
        $display("[TESTE 1] Expansao de Chave - Apendice C.1...");
        run_key_expansion(KEY_C1);

        // Conferencia pontual de RK[10] do Apendice C.1
        if (u_key_exp.rk_mem[10] !== 128'h13111d7fe3944a17f307a78b4d2b30c5) begin
            $error("FALHA RK[10] Ap. C.1! Obtido: %h", u_key_exp.rk_mem[10]);
            $fatal(1);
        end

        run_aes_block(1'b0, PT_C1, res_block);
        if (res_block !== CT_C1) begin
            $error("FALHA Cifragem Ap. C.1! Esperado: %h | Obtido: %h", CT_C1, res_block);
            $fatal(1);
        end
        $display("  -> PASS: Cifragem Apendice C.1 = %h", res_block);

        run_aes_block(1'b1, CT_C1, res_block);
        if (res_block !== PT_C1) begin
            $error("FALHA Decifragem Ap. C.1! Esperado: %h | Obtido: %h", PT_C1, res_block);
            $fatal(1);
        end
        $display("  -> PASS: Decifragem Apendice C.1 = %h", res_block);

        // ---------------------------------------------------------------------
        // TESTE 2: FIPS-197 Apendice B (Cifragem e Decifragem)
        // ---------------------------------------------------------------------
        $display("[TESTE 2] Expansao de Chave - Apendice B...");
        run_key_expansion(KEY_B);

        // Conferencia pontual de RK[1] e RK[10] do Apendice B
        if (u_key_exp.rk_mem[1] !== 128'ha0fafe1788542cb123a339392a6c7605) begin
            $error("FALHA RK[1] Ap. B! Obtido: %h", u_key_exp.rk_mem[1]);
            $fatal(1);
        end
        if (u_key_exp.rk_mem[10] !== 128'hd014f9a8c9ee2589e13f0cc8b6630ca6) begin
            $error("FALHA RK[10] Ap. B! Obtido: %h", u_key_exp.rk_mem[10]);
            $fatal(1);
        end

        run_aes_block(1'b0, PT_B, res_block);
        if (res_block !== CT_B) begin
            $error("FALHA Cifragem Ap. B! Esperado: %h | Obtido: %h", CT_B, res_block);
            $fatal(1);
        end
        $display("  -> PASS: Cifragem Apendice B = %h", res_block);

        run_aes_block(1'b1, CT_B, res_block);
        if (res_block !== PT_B) begin
            $error("FALHA Decifragem Ap. B! Esperado: %h | Obtido: %h", PT_B, res_block);
            $fatal(1);
        end
        $display("  -> PASS: Decifragem Apendice B = %h", res_block);

        $display("=========================================================");
        $display(" TODOS OS VETORES FIPS-197 APROVADOS COM SUCESSO!");
        $display("=========================================================");
        $finish;
    end

endmodule
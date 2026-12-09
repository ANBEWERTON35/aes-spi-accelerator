module minisoc_aes_key_exp (
    input  logic         clk,
    input  logic         rst_n,
    input  logic         start,       // Inicia a expansão de chave
    input  logic [127:0] key_in,      // Chave mestra de 128 bits
    input  logic [3:0]   round_idx,   // Índice da round key solicitada (0 a 10)
    output logic [127:0] round_key,   // Round key selecionada combinacionalmente
    output logic         busy,        // Indica expansão em andamento
    output logic         done         // Indica que RK[0..10] estão prontas
);

    // Banco de armazenamento das 11 Round Keys (128 bits cada)
    logic [127:0] rk_mem [0:10];
    logic [3:0]   step_cnt;
    logic         expanding;

    // Constantes de rodada Rcon[1..10] (apenas o byte mais significativo)
    function automatic logic [7:0] get_rcon(input logic [3:0] idx);
        case (idx)
            4'd1:    get_rcon = 8'h01;
            4'd2:    get_rcon = 8'h02;
            4'd3:    get_rcon = 8'h04;
            4'd4:    get_rcon = 8'h08;
            4'd5:    get_rcon = 8'h10;
            4'd6:    get_rcon = 8'h20;
            4'd7:    get_rcon = 8'h40;
            4'd8:    get_rcon = 8'h80;
            4'd9:    get_rcon = 8'h1b;
            4'd10:   get_rcon = 8'h36;
            default: get_rcon = 8'h00;
        endcase
    endfunction

    // Sinais intermediários da expansão iterativa (1 round key por ciclo)
    logic [127:0] curr_rk;
    logic [31:0]  w0, w1, w2, w3;
    logic [31:0]  rot_word;
    logic [31:0]  sub_word;
    logic [31:0]  g_out;
    logic [31:0]  nw0, nw1, nw2, nw3;
    logic [127:0] next_rk;

    assign curr_rk  = rk_mem[step_cnt - 4'd1];
    assign {w0, w1, w2, w3} = curr_rk;

    // RotWord: rotação circular de 1 byte à esquerda
    assign rot_word = {w3[23:0], w3[31:24]};

    // SubWord: 4 instâncias da S-Box já validada
    genvar i;
    generate
        for (i = 0; i < 4; i++) begin : gen_key_sbox
            minisoc_aes_sbox u_sbox (
                .in_byte  (rot_word[31 - 8*i -: 8]),
                .out_byte (sub_word[31 - 8*i -: 8])
            );
        end
    endgenerate

    // XOR com Rcon no byte mais significativo
    assign g_out   = sub_word ^ {get_rcon(step_cnt), 24'h000000};

    // Geração das 4 novas palavras de 32 bits
    assign nw0     = w0 ^ g_out;
    assign nw1     = w1 ^ nw0;
    assign nw2     = w2 ^ nw1;
    assign nw3     = w3 ^ nw2;
    assign next_rk = {nw0, nw1, nw2, nw3};

    // Máquina de estados sequencial da expansão
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            expanding <= 1'b0;
            step_cnt  <= 4'd0;
            done      <= 1'b0;
            for (int k = 0; k < 11; k++) begin
                rk_mem[k] <= 128'h0;
            end
        end else begin
            if (start && !expanding) begin
                rk_mem[0] <= key_in;
                step_cnt  <= 4'd1;
                expanding <= 1'b1;
                done      <= 1'b0;
            end else if (expanding) begin
                rk_mem[step_cnt] <= next_rk;
                if (step_cnt == 4'd10) begin
                    expanding <= 1'b0;
                    step_cnt  <= 4'd0;
                    done      <= 1'b1;
                end else begin
                    step_cnt <= step_cnt + 4'd1;
                end
            end
        end
    end

    assign busy = expanding;

    // Leitura assíncrona segura (com proteção contra índice fora de faixa 0..10)
    always_comb begin
        if (round_idx <= 4'd10) begin
            round_key = rk_mem[round_idx];
        end else begin
            round_key = 128'h0;
        end
    end

endmodule
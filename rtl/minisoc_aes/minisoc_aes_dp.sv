module minisoc_aes_dp (
    input  logic         clk,
    input  logic         rst_n,
    input  logic         start,       // Inicia processamento de 1 bloco de 128 bits
    input  logic         decrypt,     // 0: Cifragem | 1: Decifragem
    input  logic [127:0] data_in,     // Bloco de entrada (PT ou CT)
    input  logic [127:0] round_key,   // Round key vinda de minisoc_aes_key_exp
    output logic [3:0]   rk_idx,      // Índice da round key solicitada (0..10)
    output logic [127:0] data_out,    // Bloco resultante (CT ou PT)
    output logic         busy,        // Datapath em operação
    output logic         done         // Pulso/nível indicando fim da operação
);

    typedef enum logic [1:0] {
        ST_IDLE       = 2'b00,
        ST_INIT       = 2'b01,
        ST_ROUND_EXEC = 2'b10,
        ST_DONE       = 2'b11
    } dp_state_t;

    dp_state_t    curr_state, next_state;
    logic [127:0] state_reg;
    logic [3:0]   round_cnt;
    logic         bypass_mix;

    // Fios do Caminho Direto (Encrypt)
    logic [127:0] sub_out;
    logic [127:0] shift_out;
    logic [127:0] mix_out;
    logic [127:0] enc_pre_ark;
    logic [127:0] enc_round_out;

    // Fios do Caminho Inverso (Decrypt)
    logic [127:0] inv_shift_out;
    logic [127:0] inv_sub_out;
    logic [127:0] inv_ark_out;
    logic [127:0] inv_mix_out;
    logic [127:0] dec_round_out;

    // Seleção de índice da Round Key (0 na inicialização direta; 10 na inversa)
    always_comb begin
        if (curr_state == ST_INIT) begin
            rk_idx = decrypt ? 4'd10 : 4'd0;
        end else if (curr_state == ST_ROUND_EXEC) begin
            rk_idx = decrypt ? (4'd10 - round_cnt) : round_cnt;
        end else begin
            rk_idx = 4'd0;
        end
    end

    assign bypass_mix = (round_cnt == 4'd10);

    // -------------------------------------------------------------------------
    // Instanciação dos blocos combinacionais diretos (Semana 2)
    // -------------------------------------------------------------------------
    minisoc_aes_sub_bytes u_sub_bytes (
        .state_in  (state_reg),
        .state_out (sub_out)
    );

    minisoc_aes_shift_rows u_shift_rows (
        .state_in  (sub_out),
        .state_out (shift_out)
    );

    minisoc_aes_mix_columns u_mix_columns (
        .state_in  (shift_out),
        .state_out (mix_out)
    );

    assign enc_pre_ark = bypass_mix ? shift_out : mix_out;

    minisoc_aes_add_round_key u_enc_ark (
        .state_in  (enc_pre_ark),
        .round_key (round_key),
        .state_out (enc_round_out)
    );

    // -------------------------------------------------------------------------
    // Instanciação dos blocos combinacionais inversos (Semana 3)
    // -------------------------------------------------------------------------
    minisoc_aes_inv_shift_rows u_inv_shift_rows (
        .state_in  (state_reg),
        .state_out (inv_shift_out)
    );

    minisoc_aes_inv_sub_bytes u_inv_sub_bytes (
        .state_in  (inv_shift_out),
        .state_out (inv_sub_out)
    );

    minisoc_aes_add_round_key u_dec_ark (
        .state_in  (inv_sub_out),
        .round_key (round_key),
        .state_out (inv_ark_out)
    );

    minisoc_aes_inv_mix_columns u_inv_mix_columns (
        .state_in  (inv_ark_out),
        .state_out (inv_mix_out)
    );

    assign dec_round_out = bypass_mix ? inv_ark_out : inv_mix_out;

    // -------------------------------------------------------------------------
    // FSM de Controle do Datapath
    // -------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            curr_state <= ST_IDLE;
        end else begin
            curr_state <= next_state;
        end
    end

    always_comb begin
        next_state = curr_state;
        case (curr_state)
            ST_IDLE: begin
                if (start) next_state = ST_INIT;
            end
            ST_INIT: begin
                next_state = ST_ROUND_EXEC;
            end
            ST_ROUND_EXEC: begin
                if (round_cnt == 4'd10) next_state = ST_DONE;
            end
            ST_DONE: begin
                next_state = ST_IDLE;
            end
            default: next_state = ST_IDLE;
        endcase
    end

    // -------------------------------------------------------------------------
    // Atualização do Registrador de Estado e Contador de Rodadas
    // -------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_reg <= 128'h0;
            round_cnt <= 4'd0;
            data_out  <= 128'h0;
            done      <= 1'b0;
        end else begin
            case (curr_state)
                ST_IDLE: begin
                    done      <= 1'b0;
                    round_cnt <= 4'd0;
                end
                ST_INIT: begin
                    // AddRoundKey inicial (rodada 0)
                    state_reg <= data_in ^ round_key;
                    round_cnt <= 4'd1;
                end
                ST_ROUND_EXEC: begin
                    state_reg <= decrypt ? dec_round_out : enc_round_out;
                    if (round_cnt < 4'd10) begin
                        round_cnt <= round_cnt + 4'd1;
                    end
                end
                ST_DONE: begin
                    data_out <= state_reg;
                    done     <= 1'b1;
                end
                default: begin
                    state_reg <= 128'h0;
                    round_cnt <= 4'd0;
                    done      <= 1'b0;
                end
            endcase
        end
    end

    assign busy = (curr_state != ST_IDLE);

endmodule
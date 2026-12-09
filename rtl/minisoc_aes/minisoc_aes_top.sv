module minisoc_aes_top (
    input  logic         sys_clk,
    input  logic         sys_rst_n,

    // Sinais de Controle e Configuração (vindos do banco de registradores)
    input  logic         start,          // Pulso ou nível de disparo
    input  logic [2:0]   mode,           // 000: ECB, 001: CBC, 101: CTR
    input  logic         decrypt,        // 0: Cifragem, 1: Decifragem
    input  logic [8:0]   num_blocks,     // 1..256 (9 bits para representar 256)
    input  logic [127:0] key,
    input  logic [127:0] iv,
    input  logic [127:0] counter_init,

    // Sinais de Status (para o banco de registradores)
    output logic         busy,
    output logic         done,           // Sticky até novo START aceito
    output logic         error,
    output logic [8:0]   blocks_done,

    // Interface com a memória compartilhada (minisoc_memory)
    output logic [9:0]   mem_addr,
    output logic         mem_wr_en,
    output logic [31:0]  mem_wdata,
    input  logic [31:0]  mem_rdata
);

    // Codificação dos modos suportados na v1.0
    localparam logic [2:0] MODE_ECB = 3'b000;
    localparam logic [2:0] MODE_CBC = 3'b001;
    localparam logic [2:0] MODE_CTR = 3'b101;

    typedef enum logic [3:0] {
        ST_IDLE,
        ST_KEY_EXP,
        ST_READ_REQ,
        ST_READ_WAIT,
        ST_PREP_BLOCK,
        ST_CORE_START,
        ST_CORE_WAIT,
        ST_POST_BLOCK,
        ST_WRITE_WORD,
        ST_NEXT_BLOCK,
        ST_FINISH
    } state_t;

    state_t state, next_state;

    // Registradores internos de contexto (capturados no START válido)
    logic [2:0]   reg_mode;
    logic         reg_decrypt;
    logic [8:0]   reg_num_blocks;
    logic [127:0] reg_key;
    logic [127:0] reg_iv_chain;   // Armazena IV inicial e depois o ciphertext anterior (CBC)
    logic [127:0] reg_counter;    // Contador para modo CTR

    // Contadores de progresso
    logic [8:0]   block_idx;      // 0 .. reg_num_blocks - 1
    logic [1:0]   word_idx;       // 0 .. 3 (4 palavras de 32 bits por bloco)
    logic [127:0] block_in_buf;   // Bloco de 128 bits lido da memória
    logic [127:0] block_out_buf;  // Bloco de 128 bits a ser escrito in-place

    // Sinais de controle do núcleo AES (Key Expansion + Datapath)
    logic         core_start;
    logic         core_decrypt;
    logic [127:0] core_data_in;
    logic [127:0] core_data_out;
    logic         core_done;
    logic         key_exp_start;
    logic         key_exp_done;
    logic [1407:0] round_keys;    // 11 chaves de 128 bits (rodadas 0 a 10)

    // Detecção de borda de subida do START
    logic start_d;
    logic start_pulse;
    always_ff @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) start_d <= 1'b0;
        else            start_d <= start;
    end
    assign start_pulse = start && !start_d;

    // Validação de parâmetros de configuração
    logic cfg_valid;
    always_comb begin
        cfg_valid = (num_blocks >= 9'd1) && (num_blocks <= 9'd256) &&
                    ((mode == MODE_ECB) || (mode == MODE_CBC) || (mode == MODE_CTR));
    end

    // Instância da Expansão de Chave (Semana 4)
    minisoc_aes_key_exp u_key_exp (
        .clk        (sys_clk),
        .rst_n      (sys_rst_n),
        .start      (key_exp_start),
        .key        (reg_key),
        .round_keys (round_keys),
        .done       (key_exp_done)
    );

    // Instância do Datapath Iterativo AES-128 (Semanas 3-5)
    // Nota: No modo CTR, o núcleo sempre executa cifragem (decrypt = 0)
    assign core_decrypt = (reg_mode == MODE_CTR) ? 1'b0 : reg_decrypt;

    minisoc_aes_dp u_datapath (
        .clk        (sys_clk),
        .rst_n      (sys_rst_n),
        .start      (core_start),
        .decrypt    (core_decrypt),
        .data_in    (core_data_in),
        .round_keys (round_keys),
        .data_out   (core_data_out),
        .done       (core_done)
    );

    // Máquina de Estados Principal (FSM)
    always_ff @(posedge sys_clk or negedge sys_rst_n) begin
        if (!sys_rst_n) begin
            state          <= ST_IDLE;
            busy           <= 1'b0;
            done           <= 1'b0;
            error          <= 1'b0;
            blocks_done    <= 9'd0;
            reg_mode       <= 3'd0;
            reg_decrypt    <= 1'b0;
            reg_num_blocks <= 9'd0;
            reg_key        <= 128'd0;
            reg_iv_chain   <= 128'd0;
            reg_counter    <= 128'd0;
            block_idx      <= 9'd0;
            word_idx       <= 2'd0;
            block_in_buf   <= 128'd0;
            block_out_buf  <= 128'd0;
            core_data_in   <= 128'd0;
        end else begin
            case (state)
                ST_IDLE: begin
                    busy <= 1'b0;
                    if (start_pulse) begin
                        if (!cfg_valid) begin
                            // Configuração inválida: sinaliza ERROR e não processa
                            error       <= 1'b1;
                            done        <= 1'b0;
                            blocks_done <= 9'd0;
                            state       <= ST_IDLE;
                        end else begin
                            // Captura configuração e limpa status anterior (DONE sticky é limpo aqui)
                            reg_mode       <= mode;
                            reg_decrypt    <= decrypt;
                            reg_num_blocks <= num_blocks;
                            reg_key        <= key;
                            reg_iv_chain   <= iv;
                            reg_counter    <= counter_init;
                            block_idx      <= 9'd0;
                            word_idx       <= 2'd0;
                            blocks_done    <= 9'd0;
                            busy           <= 1'b1;
                            done           <= 1'b0;
                            error          <= 1'b0;
                            state          <= ST_KEY_EXP;
                        end
                    end
                end

                ST_KEY_EXP: begin
                    if (key_exp_done) begin
                        word_idx <= 2'd0;
                        state    <= ST_READ_REQ;
                    end
                end

                ST_READ_REQ: begin
                    // Endereço colocado na linha; dado estará disponível no próximo ciclo
                    state <= ST_READ_WAIT;
                end

                ST_READ_WAIT: begin
                    // Montagem big-endian: word 0 -> [127:96], word 3 -> [31:0]
                    case (word_idx)
                        2'd0: block_in_buf[127:96] <= mem_rdata;
                        2'd1: block_in_buf[95:64]  <= mem_rdata;
                        2'd2: block_in_buf[63:32]  <= mem_rdata;
                        2'd3: block_in_buf[31:0]   <= mem_rdata;
                    endcase

                    if (word_idx == 2'd3) begin
                        state <= ST_PREP_BLOCK;
                    end else begin
                        word_idx <= word_idx + 2'd1;
                        state    <= ST_READ_REQ;
                    end
                end

                ST_PREP_BLOCK: begin
                    // Seleção da entrada do núcleo AES conforme o modo
                    case (reg_mode)
                        MODE_ECB: core_data_in <= block_in_buf;
                        MODE_CBC: core_data_in <= reg_decrypt ? block_in_buf : (block_in_buf ^ reg_iv_chain);
                        MODE_CTR: core_data_in <= reg_counter;
                        default:  core_data_in <= block_in_buf;
                    endcase
                    state <= ST_CORE_START;
                end

                ST_CORE_START: begin
                    state <= ST_CORE_WAIT;
                end

                ST_CORE_WAIT: begin
                    if (core_done) begin
                        state <= ST_POST_BLOCK;
                    end
                end

                ST_POST_BLOCK: begin
                    // Pós-processamento e atualização de IV / Counter para o próximo bloco
                    case (reg_mode)
                        MODE_ECB: begin
                            block_out_buf <= core_data_out;
                        end
                        MODE_CBC: begin
                            if (reg_decrypt) begin
                                block_out_buf <= core_data_out ^ reg_iv_chain;
                                reg_iv_chain  <= block_in_buf; // Próximo IV = ciphertext atual
                            end else begin
                                block_out_buf <= core_data_out;
                                reg_iv_chain  <= core_data_out; // Próximo IV = ciphertext gerado
                            end
                        end
                        MODE_CTR: begin
                            block_out_buf <= block_in_buf ^ core_data_out;
                            reg_counter   <= reg_counter + 128'd1; // Incremento padrão de 128 bits
                        end
                        default: block_out_buf <= core_data_out;
                    endcase
                    word_idx <= 2'd0;
                    state    <= ST_WRITE_WORD;
                end

                ST_WRITE_WORD: begin
                    if (word_idx == 2'd3) begin
                        state <= ST_NEXT_BLOCK;
                    end else begin
                        word_idx <= word_idx + 2'd1;
                    end
                end

                ST_NEXT_BLOCK: begin
                    blocks_done <= block_idx + 9'd1;
                    if ((block_idx + 9'd1) == reg_num_blocks) begin
                        state <= ST_FINISH;
                    end else begin
                        block_idx <= block_idx + 9'd1;
                        word_idx  <= 2'd0;
                        state     <= ST_READ_REQ;
                    end
                end

                ST_FINISH: begin
                    busy  <= 1'b0;
                    done  <= 1'b1; // Permanece em 1 (sticky) até novo START válido
                    state <= ST_IDLE;
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

    // Saídas combinacionais de controle e interface de memória
    assign key_exp_start = (state == ST_IDLE) && start_pulse && cfg_valid;
    assign core_start    = (state == ST_CORE_START);

    // Endereço linear na memória: (block_idx * 4) + word_idx
    assign mem_addr  = {block_idx[7:0], word_idx};
    assign mem_wr_en = (state == ST_WRITE_WORD);

    always_comb begin
        case (word_idx)
            2'd0: mem_wdata = block_out_buf[127:96];
            2'd1: mem_wdata = block_out_buf[95:64];
            2'd2: mem_wdata = block_out_buf[63:32];
            2'd3: mem_wdata = block_out_buf[31:0];
        endcase
    end

endmodule
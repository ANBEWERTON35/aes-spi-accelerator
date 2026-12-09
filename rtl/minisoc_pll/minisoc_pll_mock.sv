`timescale 1ns / 1ps

module minisoc_pll_mock (
    input  logic       clk,          // Clock de referência (2 GHz)
    input  logic       rst_n,
    input  logic       enable_i,     // SYSTEM_CONTROL.PLL_ENABLE
    input  logic [1:0] div_sel_i,    // 00:/1, 01:/2, 10:/4, 11:/8
    output logic       o_locked,     // SYSTEM_STATUS.PLL_LOCKED
    output logic       sys_clk       // Clock dividido de sistema
);

    // LFSR de 8 bits para gerar atraso pseudoaleatório de travamento (lock)
    logic [7:0] lfsr;
    logic [7:0] lock_target;
    logic [7:0] lock_cnt;
    logic       enable_d;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            lfsr <= 8'hA5;
        end else begin
            lfsr <= {lfsr[6:0], lfsr[7] ^ lfsr[5] ^ lfsr[4] ^ lfsr[3]};
        end
    end

    // Controle de travamento (o_locked)
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            enable_d    <= 1'b0;
            lock_target <= 8'd64;
            lock_cnt    <= 8'd0;
            o_locked    <= 1'b0;
        end else begin
            enable_d <= enable_i;

            if (!enable_i) begin
                lock_cnt <= 8'd0;
                o_locked <= 1'b0;
            end else begin
                // Captura alvo pseudoaleatório (32..95 ciclos) na subida de enable_i
                if (!enable_d) begin
                    lock_target <= 8'd32 + {2'b00, lfsr[5:0]};
                    lock_cnt    <= 8'd0;
                    o_locked    <= 1'b0;
                end else if (!o_locked) begin
                    if (lock_cnt >= lock_target) begin
                        o_locked <= 1'b1;
                    end else begin
                        lock_cnt <= lock_cnt + 8'd1;
                    end
                end
            end
        end
    end

    // Contador divisor de clock para /2, /4 e /8
    logic [2:0] div_cnt;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            div_cnt <= 3'd0;
        end else if (!enable_i || !o_locked) begin
            div_cnt <= 3'd0;
        end else begin
            div_cnt <= div_cnt + 3'd1;
        end
    end

    // Geração de sys_clk: bloqueado em 0 enquanto desabilitado ou destravado
    always_comb begin
        if (!enable_i || !o_locked) begin
            sys_clk = 1'b0;
        end else begin
            case (div_sel_i)
                2'b00:   sys_clk = clk;         // /1 (2 GHz)
                2'b01:   sys_clk = div_cnt[0];  // /2 (1 GHz)
                2'b10:   sys_clk = div_cnt[1];  // /4 (500 MHz)
                2'b11:   sys_clk = div_cnt[2];  // /8 (250 MHz)
                default: sys_clk = 1'b0;
            endcase
        end
    end

endmodule
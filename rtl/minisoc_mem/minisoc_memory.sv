module minisoc_memory (
    // Seleção de posse (SYSTEM_CONTROL.MEM_SEL_AES)
    input  logic        mem_sel_aes,

    // Interface Externa (MEMORY DATA - domínio mem_clk)
    input  logic        mem_clk,
    input  logic [9:0]  mem_i_addr,
    input  logic        mem_i_wr_en,
    input  logic [31:0] mem_i_data,
    output logic [31:0] mem_o_data,

    // Interface Interna (AES Engine - domínio sys_clk)
    input  logic        aes_clk,
    input  logic [9:0]  aes_addr,
    input  logic        aes_wr_en,
    input  logic [31:0] aes_wdata,
    output logic [31:0] aes_rdata
);

    // Array de 1024 palavras de 32 bits (sem reset, conforme especificação)
    logic [31:0] mem [0:1023];

    // Multiplexação dos sinais da porta única
    logic        sram_clk;
    logic [9:0]  sram_addr;
    logic        sram_wr_en;
    logic [31:0] sram_wdata;
    logic [31:0] sram_rdata;

    assign sram_clk   = mem_sel_aes ? aes_clk   : mem_clk;
    assign sram_addr  = mem_sel_aes ? aes_addr  : mem_i_addr;
    assign sram_wr_en = mem_sel_aes ? aes_wr_en : mem_i_wr_en;
    assign sram_wdata = mem_sel_aes ? aes_wdata : mem_i_data;

    // Operação síncrona single-port (write-first / read-during-write padrão)
    always_ff @(posedge sram_clk) begin
        if (sram_wr_en) begin
            mem[sram_addr] <= sram_wdata;
        end
        sram_rdata <= mem[sram_addr];
    end

    // Roteamento do dado lido apenas para o dono ativo (evita vazamento de dados)
    assign mem_o_data = (!mem_sel_aes) ? sram_rdata : 32'h0000_0000;
    assign aes_rdata  = (mem_sel_aes)  ? sram_rdata : 32'h0000_0000;

endmodule
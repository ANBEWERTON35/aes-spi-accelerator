# ==============================================================================
#   Makefile - MiniSoC AES-128 + SPI Accelerator
# ==============================================================================

# Testbench ativo (Semana 05: SPI front-end, Regfile e PLL mock)
TOP_TB      = tb_semana_06.sv
TB_SRCS     = tb/$(TOP_TB).sv

# Fontes RTL organizadas por subsistema
AES_SRCS    = $(wildcard rtl/minisoc_aes/*.sv)
SPI_SRCS    = $(wildcard rtl/minisoc_spi/*.sv)
CDC_SRCS    = $(wildcard rtl/minisoc_cdc/*.sv)
MEM_SRCS    = $(wildcard rtl/minisoc_mem/*.sv)
PLL_SRCS    = $(wildcard rtl/minisoc_pll/*.sv)
TOP_SRCS    = $(wildcard rtl/minisoc_top.sv)

# Fontes específicas da Semana 05 (para lint focado) e completas do projeto
W05_SRCS    = $(SPI_SRCS) $(PLL_SRCS)
RTL_SRCS    = $(AES_SRCS) $(SPI_SRCS) $(CDC_SRCS) $(MEM_SRCS) $(PLL_SRCS) $(TOP_SRCS)

# Ferramentas Synopsys
VLOGAN      = vlogan
VCS         = vcs
VERDI       = verdi

# Flags de compilação, lint e simulação (-timescale=1ns/1ps resolve Error-[ITSFM])
VLOGAN_FLAGS = -full64 -sverilog -kdb +v2k -timescale=1ns/1ps
VCS_FLAGS    = -full64 -debug_access+all -kdb -timescale=1ns/1ps -l vcs_compile.log
LINT_FLAGS   = -full64 -sverilog +lint=all -timescale=1ns/1ps -l scripts/lint_semana_05.log
SIM_EXEC     = ./simv

.PHONY: all analyze compile run lint verdi clean

# Alvo padrão: analisa, compila e executa a simulação
all: analyze compile run

# 1. Análise dos ficheiros SystemVerilog (vlogan)
analyze:
	@echo "=== [1/3] Análise de RTL e Testbench ($(TOP_TB)) ==="
	$(VLOGAN) $(VLOGAN_FLAGS) $(RTL_SRCS)
	$(VLOGAN) $(VLOGAN_FLAGS) $(TB_SRCS)

# 2. Elaboração e Geração do Binário (vcs)
compile:
	@echo "=== [2/3] Elaboração com VCS ==="
	$(VCS) $(VCS_FLAGS) $(TOP_TB) -o simv

# 3. Execução da Simulação
run:
	@echo "=== [3/3] Executando simulação ($(TOP_TB)) ==="
	$(SIM_EXEC) -l simv.log

# 4. Verificação de Lint da Semana 05
lint:
	@echo "=== Executando verificação de Lint com VCS (Semana 05) ==="
	@mkdir -p scripts
	$(VCS) $(LINT_FLAGS) $(W05_SRCS)

# 5. Visualização no Verdi (Opcional)
verdi:
	@echo "=== A abrir o Verdi ==="
	$(VERDI) -ssf novas.fsdb -noupdate &

# Limpeza de ficheiros temporários
clean:
	@echo "=== Limpando arquivos de simulação ==="
	rm -rf csrc simv simv.daidir ucli.key
	rm -rf AN.DB work.lib++ 64
	rm -rf novas.* verdiLog verdi_config_files
	rm -rf *.log *.fsdb *.vcd
RTL_DIR ?= rtl
OBJ     ?= build/obj
TB      ?= build/tb_fpu
WARN    ?= -Wall
COUNT   ?= 20000000
SEED    ?= 1

RTL := $(addprefix $(RTL_DIR)/,fpu_pkg.sv fpu_classify.sv fpu_direct.sv fpu_fma_special.sv fpu_norm_ctrl.sv fpu_norm_shift.sv fpu_divsqrt.sv rv32f_fpu.sv)
SF  := $(CURDIR)/build/berkeley/berkeley-softfloat-3
SFLIB := $(SF)/build/Linux-x86_64-GCC/softfloat.a

.PHONY: all lint test testfloat testfloat-full sqrt-all latency rand bugs synth clean
all: lint test

lint:
	verilator --lint-only -Wall --top-module rv32f_fpu $(RTL)

test: testfloat rand

testfloat: $(TB)        ## TestFloat level 1, all rounding modes
	scripts/testfloat.sh 1

testfloat-full: $(TB)   ## TestFloat level 2, several minutes
	scripts/testfloat.sh 2

sqrt-all: $(TB)         ## every significand and exponent parity, all rounding modes
	printf '%s\n' rne rtz rdn rup rmm | xargs -P $$(nproc) -I{} $(TB) sqrtall {}

latency: $(TB)          ## measured cycles for each operation
	$(TB) latency

rand: $(TB)             ## random mix of all operations against SoftFloat
	$(TB) rand $(COUNT) $(SEED)

bugs: $(TB)             ## bug injection
	python3 scripts/bug_injection.py

synth:                  ## ECP5 place and route
	scripts/synth_ecp5.sh

$(SFLIB):
	scripts/get_berkeley.sh

$(TB): $(RTL) tb/tb_fpu.cpp $(SFLIB)
	@mkdir -p $(dir $(TB))
	verilator --cc --exe --build -j 2 -O3 $(WARN) --top-module rv32f_fpu --Mdir $(OBJ) \
	  -CFLAGS "-O2 -std=c++17 -I$(SF)/source/include" -o $(abspath $(TB)) \
	  $(RTL) $(CURDIR)/tb/tb_fpu.cpp $(SFLIB) > $(TB).log || (cat $(TB).log; exit 1)

clean:
	rm -rf build

RTL_DIR ?= rtl
OBJ     ?= build/obj
TB      ?= build/tb_fpu
WARN    ?= -Wall
COUNT   ?= 20000000
SEED    ?= 1

RTL := $(addprefix $(RTL_DIR)/,fpu_pkg.sv fpu_classify.sv fpu_direct.sv fpu_fma_special.sv fpu_norm_ctrl.sv fpu_norm_shift.sv fpu_divsqrt.sv rv32f_fpu.sv)
SF  := $(CURDIR)/build/berkeley/berkeley-softfloat-3
SFLIB := $(SF)/build/Linux-x86_64-GCC/softfloat.a
SFPIC := $(SF)/build/Linux-x86_64-GCC-PIC
SFSO  := $(SFPIC)/libsoftfloat.so

.PHONY: all lint test testfloat testfloat-full sqrt-all latency rand bugs cocotb synth clean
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

cocotb: $(SFSO)         ## cocotb testbench (needs cocotb, e.g. from OSS CAD Suite)
	python3 tb/cocotb/run.py

synth:                  ## ECP5 place and route
	scripts/synth_ecp5.sh

$(SFLIB):
	scripts/get_berkeley.sh

# The same SoftFloat sources, built position independent so that Python can load them.
$(SFSO): $(SFLIB)
	mkdir -p $(SFPIC) && cp $(SF)/build/Linux-x86_64-GCC/Makefile $(SF)/build/Linux-x86_64-GCC/platform.h $(SFPIC)/
	$(MAKE) -s -C $(SFPIC) SOURCE_DIR=$(SF)/source SPECIALIZE_TYPE=RISCV COMPILE_C='gcc -c -fPIC -Werror-implicit-function-declaration -DSOFTFLOAT_FAST_INT64 $$(SOFTFLOAT_OPTS) $$(C_INCLUDES) -O2 -o $$@'
	gcc -shared -o $@ -Wl,--whole-archive $(SFPIC)/softfloat.a -Wl,--no-whole-archive

$(TB): $(RTL) tb/tb_fpu.cpp $(SFLIB)
	@mkdir -p $(dir $(TB))
	verilator --cc --exe --build -j 2 -O3 $(WARN) --top-module rv32f_fpu --Mdir $(OBJ) \
	  -CFLAGS "-O2 -std=c++17 -I$(SF)/source/include" -o $(abspath $(TB)) \
	  $(RTL) $(CURDIR)/tb/tb_fpu.cpp $(SFLIB) > $(TB).log || (cat $(TB).log; exit 1)

clean:
	rm -rf build

# make            run all 29 tests
# make TC=20      run one test
# make TC=20 VERBOSE=1 DUMP=1   print every clock, write udc.vcd
SRC  = ../rtl/udc_modified.v ../tb/tb_udc_modified.v
ARGS = $(if $(TC),+TC=$(TC)) $(if $(VERBOSE),+VERBOSE) $(if $(DUMP),+DUMP)

run: udc.out
	vvp udc.out $(ARGS)

udc.out: $(SRC)
	iverilog -Wall -o $@ $(SRC)

clean:
	rm -f udc.out udc.vcd

.PHONY: run clean

.PHONY: sim sim-chip lint harden harden-nodrc openroad klayout clean

sim:
	@mkdir -p build
	iverilog -g2012 -Wall -s rv32i_core_tb -o build/rv32i_core_tb.vvp rtl/rv32i_core.sv tb/rv32i_core_tb.sv
	vvp build/rv32i_core_tb.vvp

sim-chip:
	@mkdir -p build
	iverilog -g2012 -Wall -s chip_core_tb -o build/chip_core_tb.vvp rtl/rv32i_core.sv rtl/chip_core.sv tb/chip_core_tb.sv
	vvp build/chip_core_tb.vvp

lint:
	verilator --lint-only --Wall --Wno-fatal rtl/rv32i_core.sv rtl/chip_core.sv

harden:
	librelane librelane/config.yaml --pdk ihp-sg13g2 --pdk-root "$${PDK_ROOT}" --manual-pdk --save-views-to final/

harden-nodrc:
	librelane librelane/config.yaml --pdk ihp-sg13g2 --pdk-root "$${PDK_ROOT}" --manual-pdk --save-views-to final/ --skip KLayout.DRC --skip Magic.DRC --skip KLayout.Antenna --skip KLayout.Density

openroad:
	librelane librelane/config.yaml --pdk ihp-sg13g2 --pdk-root "$${PDK_ROOT}" --manual-pdk --last-run --flow OpenInOpenROAD

klayout:
	librelane librelane/config.yaml --pdk ihp-sg13g2 --pdk-root "$${PDK_ROOT}" --manual-pdk --last-run --flow OpenInKLayout

clean:
	$(RM) -r build librelane/runs final

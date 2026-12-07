#!/bin/sh
# G2 setup : run once from ~/cm0_g2  ->  sh setup_g2.sh
# touches only copies under ~/cm0_g2 (original ~/SoC and ~/archive untouched)
set -e
G=$HOME/cm0_g2
SYS=$G/SoC/SoC_make_G45/TOP/RTL/verilog_smkcow/cmsdk_mcu_system.v
RUN=$G/SoC/SoC_make_G45/TOP/SIM/G2

# 1. V3 RTL (5 ns final) + G1 wrapper
mkdir -p $G/v3
cp $HOME/PROJ1/proj1_make/TOP/RTL/UART_V3_padall_ro_bf/uart_*.v $G/v3/
cp $HOME/PROJ1/proj1_make/TOP/SIM/TESTBENCH/UART_V3/7_cmsdk_g1/rtl/cmsdk_uart_v3_wrapper.v $G/v3/

# 2. PDK library link
# PDK link for the relative paths in run_function.tcl (site specific)
# ln -s <PDK_ROOT> $G/SoC/<PDK_DIR>

# 3. run directory
mkdir -p $RUN
cp $G/g2_v3_inst.vh $G/g2_dbg.vh $G/hello.hex $G/run_g2.tcl $RUN/
cp $G/SoC/SoC_make_G45/TOP/SIM/TESTBENCH/tb_cmsdk_mcu.v $RUN/tb_g2.v
sed -i 's/#32700 \$stop;/$shm_open("g2.shm"); $shm_probe(tb_cmsdk_mcu, "AS");\n\t#3000000 $stop;/' $RUN/tb_g2.v

# 4. system patch (copy) : ext port 12 -> UART V3, IRQ -> intisr_cm0[16]
[ -f $SYS.orig ] || cp $SYS $SYS.orig
cp $SYS.orig $SYS
sed -i 's/\.APB_EXT_PORT12_ENABLE   (0)/.APB_EXT_PORT12_ENABLE   (1)/' $SYS
sed -i 's/\.ext12_psel    ()/.ext12_psel    (v3_psel)/' $SYS
sed -i "s/\.ext12_prdata  (32'h00000000)/.ext12_prdata  (v3_prdata)/" $SYS
sed -i "s/\.ext12_pready  (1'b1)/.ext12_pready  (v3_pready)/" $SYS
sed -i "s/\.ext12_pslverr (1'b0)/.ext12_pslverr (v3_pslverr)/" $SYS
sed -i 's/| gpio0_intr;/| gpio0_intr | {v3_zero15, v3_irq};/' $SYS
sed -i '/\/\/ APB subsystem for timers, UARTs/i `include "g2_v3_inst.vh"' $SYS

echo "=== diff (system)"; diff $SYS.orig $SYS || true
echo "=== tb"; grep -n "shm_open\|3000000\|hello.hex" $RUN/tb_g2.v
echo "=== v3"; ls $G/v3

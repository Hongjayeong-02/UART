#!/bin/sh
# UART V4 lint + structural CDC check (Cadence HAL, Xcelium 22.03)
# run : sh run_hal.sh   (from UART_V4/6_verify/lint)
# RTL : V4 rtl/ + reused V3 modules (uart_tx, uart_irq)
RTL=../../1_rtl
V3=../../1_rtl/v3_reuse

rm -rf xcelium.d
xrun -hal -top uart_v4_apb \
     $RTL/*.v $V3/uart_tx.v $V3/uart_irq.v \
     -l hal_v4.log

# tag count (severity, tool, tag)
grep -o "^[a-z]*: \*[EWN],[A-Z0-9_]*" hal_v4.log | sort | uniq -c | sort -rn > hal_tags.txt
echo "errors      : $(grep -c '\*E,' hal_v4.log)"
echo "CLKDMN      : $(grep -c ',CLKDMN' hal_v4.log)"
echo "INSYNC      : $(grep -c ',INSYNC' hal_v4.log)"
echo "UNCINW/UNDRIV: $(grep -c ',UNCINW\|,UNDRIV' hal_v4.log)"

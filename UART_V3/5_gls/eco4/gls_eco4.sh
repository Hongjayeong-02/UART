#!/bin/bash
# V3 5 ns PAD top : ECO4(hold ECO + 2차 DRV ECO) 최종 netlist post-layout GLS
#   netlist/SDF : PNR_5NS_PADALL_RO_BF_HOLDOFF/outputs_eco4 (sdf_eco4.tcl 로 RC 재추출 후 다시 씀)
#   TB / 옵션 / 셀 모델 / timing check 제외(-tfile, RX synchronizer 첫 단 1개)는
#   ECO 전 5 ns GLS(glro5.sh, ro5_gls_results.txt)와 똑같이 맞춰 ECO 전후를 비교한다.
#   조합 : SS(max) / FF(min) SDF  x  TB clock 200 MHz(at-speed) / 48 MHz
#   cd ~/uart_work/eco4_gls ; bash gls_eco4.sh
T=~/PROJ1/proj1_make/TOP
N=$T/PNR/PNR_5NS_PADALL_RO_BF_HOLDOFF/outputs_eco4
G=~/uart_work/eco4_gls/run
R=~/UART_repo/UART_V3
TB=$R/2_tb/tb_uart_v3_final_gl.v
REF=$R/6_verify/regression/rsync_pf.txt
NET=$N/uart_chip_top_allpad_eco4_hier.v
OLD=~/tools/glro.sh
TOPM=tb_uart_v3_final_gl
stop() { echo "STOP: $*"; exit 1; }

[ -f $OLD ] || stop "$OLD 없음 (셀/PAD 모델 경로를 여기서 가져옴)"
STD=$(grep '^STD=' $OLD | cut -d= -f2)
PAD=$(grep '^PAD=' $OLD | cut -d= -f2)
SSV=$(grep -o 'CELL=\$STD/[A-Za-z0-9_]*\.v' $OLD | head -1 | sed "s#CELL=\$STD#$STD#")
FFV=$(grep -o 'CELL=\$STD/[A-Za-z0-9_]*\.v' $OLD | sed -n 2p | sed "s#CELL=\$STD#$STD#")
SSP=$(grep -o 'PADV=\$PAD/[A-Za-z0-9_]*\.v' $OLD | head -1 | sed "s#PADV=\$PAD#$PAD#")
FFP=$(grep -o 'PADV=\$PAD/[A-Za-z0-9_]*\.v' $OLD | sed -n 2p | sed "s#PADV=\$PAD#$PAD#")
[ -f "$FFV" ] || FFV=$SSV
for f in $NET $N/uart_chip_top_allpad_eco4_max.sdf $N/uart_chip_top_allpad_eco4_min.sdf $TB $REF $SSV $SSP $FFP; do
  [ -f "$f" ] || stop "없음: $f"
done
echo "== netlist : $(grep -c '^module ' $NET) modules, ECO buffer(FE_ECO) $(grep -c 'FE_ECO' $NET) 줄"

rm -rf $G && mkdir -p $G && cd $G
for m in max min; do
  M=MAXIMUM; [ $m = min ] && M=MINIMUM
  for f in 200 48; do
    printf 'SDF_FILE = "%s/uart_chip_top_allpad_eco4_%s.sdf",\nSCOPE = %s.uut,\nLOG_FILE = "sdf_eco4_%s_%s.log",\nMTM_CONTROL = "%s",\nSCALE_TYPE = "FROM_%s";\n' \
      $N $m $TOPM $m $f $M $M > eco4_${m}_${f}.cmd
  done
done
sed 's/^uart_apb uut (/uart_chip_top_allpad uut (/' $TB > tb_ro_48m.v
sed 's/^always #10.41667 clk = ~clk;/always #2.5 clk = ~clk;   \/\/ 200 MHz (5 ns) at-speed/' tb_ro_48m.v > tb_ro_200m.v
grep -q '^uart_chip_top_allpad uut (' tb_ro_48m.v || stop "DUT 교체 실패"
grep -q '^always #2.5 clk' tb_ro_200m.v || stop "200 MHz clock 교체 실패"
SYNC1=$(grep -o 'uut_uart_core_uut_rx_fifo_uut_rx_r_rxMeta_reg' $NET | head -1)
[ -n "$SYNC1" ] || stop "netlist 에 r_rxMeta_reg 없음 (계층 이름 확인 필요)"
echo "PATH $TOPM.uut.u_uart_apb.$SYNC1 -tcheck" > sync1.tfile
echo "== tfile : $(cat sync1.tfile)"

for m in max min; do
  if [ $m = max ]; then CELL=$SSV; PADV=$SSP; else CELL=$FFV; PADV=$FFP; fi
  for f in 200 48; do
    L=eco4_${m}_${f}
    xrun -64bit -clean -access +r -neg_tchk -sdf_verbose -timescale 1ns/1ps \
         -sdf_cmd_file $L.cmd -tfile sync1.tfile -define NO_DUMP -top $TOPM \
         tb_ro_${f}m.v $NET $CELL $PADV -l $L.log > /dev/null 2>&1
    [ -f $L.log ] || stop "$L.log 없음"
    grep 'PASS\|FAIL' $L.log | grep -v '^xrun\|^xmsim\|^xmelab' > ${L}_pf.txt
    same=$(diff -q $REF ${L}_pf.txt > /dev/null && echo "RTL과 동일" || echo "!! RTL과 다름")
    { echo "== $L : PASS $(grep -c '^PASS:' ${L}_pf.txt) / FAIL $(grep -c '^FAIL' ${L}_pf.txt) / *E $(grep -c '\*E,' $L.log) | $same"
      echo "   $(grep 'Annotation completed' $L.log | head -1 | sed 's/^ *//')"
      echo "   SDF warnings: $(grep -o '\*W,SDF[A-Z]*' $L.log | sort | uniq -c | tr '\n' ' ')"
      echo "   Timing violation $(grep -c 'Timing violation' $L.log) | Glitch $(grep -c 'Glitch suppression' $L.log) | tfile $(grep -c 'sync1.tfile' $L.log) 줄"
    } | tee -a eco4_gls_results.txt
    grep -m3 'Timing violation' -A2 $L.log | cut -c1-120
  done
done
echo
echo "== ECO 전 (5 ns, PNR_5NS_PADALL_RO_BF) : $R/5_gls/ro5/ro5_gls_results.txt"
grep '^== ro5' $R/5_gls/ro5/ro5_gls_results.txt
echo "== done"

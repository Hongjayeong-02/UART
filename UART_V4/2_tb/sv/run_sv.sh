#!/bin/bash
# UART V4 SystemVerilog random regression (Xcelium, class-free TB)
#   cd ~/UART_V4 ; bash tb/sv/run_sv.sh [seeds] [iters] [mode]
#     seeds : 시드 목록 (기본 "1 2 3 4 5 6 7 8")    iters : 시드당 반복 (기본 40)
#     mode  : lab    = covergroup 끔, SVA 대신 같은 규칙의 절차형 체크 (기본, 실습 서버 라이선스로 실행 가능)
#             nocov  = covergroup 끔, concurrent SVA 사용
#             full   = covergroup + SVA (-coverage functional)
#   모든 모드 : 카운터 기반 기능 커버리지(FCOV) 출력, 시드 합집합으로 hole 요약
#   elab 1회 -> 시드별 실행 -> 요약 (imc 가 있으면 coverage merge)
#   결과 : tb/sv/out/  (seed_<n>.log, cov_summary.txt, cov_detail.txt, result.txt)
cd ~/UART_V4 || exit 1
SEEDS=${1:-"1 2 3 4 5 6 7 8"}
ITER=${2:-40}
MODE=${3:-lab}
case $MODE in
  full)   CO="-coverage functional -covoverwrite -covworkdir tb/sv/out/cov_work -covscope v4"; DF="" ;;
  nocov)  CO=""; DF="-define NO_COVER" ;;
  lab)    CO=""; DF="-define NO_COVER -define NO_SVA" ;;
  *) echo "mode : lab | nocov | full"; exit 1 ;;
esac
TB=tb/sv/tb_uart_v4_rand.sv
O=tb/sv/out
RTL="rtl/uart_async_fifo.v rtl/uart_v4_cfg_cdc.v rtl/uart_v4_baud_gen.v rtl_v3/uart_tx.v rtl/uart_v4_rx.v \
rtl/uart_v4_core.v rtl/uart_v4_sync_level.v rtl/uart_v4_event_sync.v rtl/uart_v4_rst_sync.v rtl_v3/uart_irq.v rtl/uart_v4_apb.v"
[ -f $TB ] || { echo "MISSING $TB"; exit 1; }
rm -rf $O ; mkdir -p $O

# 1) 컴파일/엘라보레이트 1회 (coverage : covergroup 만, 코드 커버리지는 끔)
xrun -64bit -sv -timescale 1ns/1ps -elaborate -clean \
     $CO $DF -xmlibdirname $O/xcelium.d -top tb_uart_v4_rand $RTL $TB -l $O/elab.log > /dev/null 2>&1
if ! grep -q "Writing initial simulation snapshot" $O/elab.log ; then
  echo "ELAB FAIL : $O/elab.log 확인"; grep "\*E," $O/elab.log | head -20; exit 1
fi
echo "mode $MODE  elab ok  (*W, $(grep -c '\*W,' $O/elab.log))"

# 2) 시드별 실행 (같은 snapshot 재사용)
for s in $SEEDS; do
  xrun -64bit -R -xmlibdirname $O/xcelium.d -svseed $s +ITER=$ITER \
       $([ $MODE = full ] && echo "-covoverwrite -covworkdir $O/cov_work -covscope v4 -covtest seed_$s") \
       -l $O/seed_$s.log > /dev/null 2>&1
  r=$(grep -E "ALL PASS|FAIL tb_|NOLICN" $O/seed_$s.log | tail -1)
  c=$(grep "^RESULT" $O/seed_$s.log | tail -1)
  printf "seed %-4s %s\n          %s\n" $s "$r" "$c" | tee -a $O/result.txt
done

# 3) 요약 (imc 가 PATH 에 없으면 merge 생략, 시드별 COVER 줄로 대신)
echo
echo "== 요약"
echo "PASS seeds : $(grep -c 'ALL PASS' $O/result.txt) / $(echo $SEEDS | wc -w)"
grep -h "NOLICN\|\*F,\|\*E," $O/seed_*.log | sort | uniq -c | head -5
grep -h "FAIL SVA\|FAIL CHK" $O/seed_*.log | cut -d@ -f1 | sort | uniq -c | head -10
N=$(echo $SEEDS | wc -w)
echo "== FCOV (seed 별 최소~최대 / 시드 합집합 hole)"
grep -h "^FCOV [a-z]" $O/seed_*.log | awk '{k=$2; v=$3; t=$5; if(!(k in mn)||v<mn[k])mn[k]=v; if(v>mx[k])mx[k]=v; tot[k]=t} END{for(k in tot) printf "  %-12s %s~%s / %s\n",k,mn[k],mx[k],tot[k]}' | sort
grep -h "FCOV   hole" $O/seed_*.log | sort | uniq -c | awk -v n=$N '$1==n{print "  union hole :",$0; h++} END{if(!h) print "  union hole : 없음 (모든 bin 이 어느 시드에서든 hit)"}'
grep -h "^PROTO" $O/seed_*.log | awk '{n+=$7} END{if(n) printf "PROTO 7 APB/IRQ/X rules, %d PCLK cycles (all seeds, procedural)\n", n}'
if [ $MODE = full ] && which imc > /dev/null 2>&1 ; then
  printf "merge %s/cov_work/v4/* -out all -overwrite\nload -run %s/cov_work/v4/all\nreport -summary -metrics covergroup -out %s/cov_summary.txt\nreport -detail -metrics covergroup -all -out %s/cov_detail.txt\nexit\n" $O $O $O $O > $O/imc.tcl
  imc -exec $O/imc.tcl -logfile $O/imc.log > /dev/null 2>&1
  echo "== merged covergroup (imc)"; head -40 $O/cov_summary.txt
elif [ $MODE = full ] ; then
  echo "== imc 없음 : covergroup merge 생략 (FCOV 로 대신)"
fi
echo "== done"

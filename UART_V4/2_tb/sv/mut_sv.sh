#!/bin/bash
# UART V4 SV TB 구분력 확인 (mutation) : RTL 에 버그를 하나씩 넣고 TB 가 FAIL 하는지 본다
#   cd ~/UART_V4 ; bash tb/sv/mut_sv.sh
#   원본 rtl/ 은 건드리지 않음 : /tmp/uv4_mut/<name>/ 에 복사본을 만들어 수정
#   M1 uart_tx  : parity 누적에서 data bit0 빠짐        -> TX parity 오류로 검출되어야 함
#   M2 uart_irq : overflow sticky 의 W1C clear 막힘     -> W1C / sticky 기대값으로 검출되어야 함
#   M3 uart_irq : frame error sticky set 막힘           -> IRQ_STATUS frame sticky 로 검출되어야 함
cd ~/UART_V4 || exit 1
W=/tmp/uv4_mut ; rm -rf $W ; mkdir -p $W
TB=tb/sv/tb_uart_v4_rand.sv
mk() {  # name file sed-expr
  mkdir -p $W/$1 ; cp -r rtl rtl_v3 $W/$1/
  sed -i "$3" $W/$1/$2
  if cmp -s $2 $W/$1/$2 ; then
    echo "$1 : 수정이 적용되지 않음 ($2)"; return 1
  fi
}
mk M1 rtl_v3/uart_tx.v  's/r_parityBit <= r_parityBit ^ r_txData\[0\]/r_parityBit <= r_parityBit/'
mk M2 rtl_v3/uart_irq.v "s/if (i_irqClear\[4\])/if (1'b0)/"
mk M3 rtl_v3/uart_irq.v "s/if (i_frameErr)/if (1'b0)/"
printf "%-4s %-28s %s\n" mut result "first failure" | tee $W/summary.txt
for m in M1 M2 M3 ; do
  R=$W/$m
  ( cd $R && xrun -64bit -clean -sv -timescale 1ns/1ps -define NO_COVER -define NO_SVA \
      rtl/uart_async_fifo.v rtl/uart_v4_cfg_cdc.v rtl/uart_v4_baud_gen.v rtl_v3/uart_tx.v rtl/uart_v4_rx.v \
      rtl/uart_v4_core.v rtl/uart_v4_sync_level.v rtl/uart_v4_event_sync.v rtl/uart_v4_rst_sync.v rtl_v3/uart_irq.v \
      rtl/uart_v4_apb.v ~/UART_V4/$TB -top tb_uart_v4_rand -svseed 1 +ITER=10 -l $m.log > /dev/null 2>&1 )
  r=$(grep -E "ALL PASS|FAIL tb_|NOLICN" $R/$m.log | tail -1)
  f=$(grep -m1 "^FAIL" $R/$m.log | cut -c1-70)
  printf "%-4s %-28s %s\n" $m "$r" "$f" | tee -a $W/summary.txt
done
echo "== 기대 : 3개 모두 FAIL (PASS 가 나오면 그 버그를 TB 가 못 잡는 것)"
echo "== done"

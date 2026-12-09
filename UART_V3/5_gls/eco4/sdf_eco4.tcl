## Innovus : ECO4 final DB (ChipFinish_after_ECO4) -> GLS 입력 다시 쓰기
##   outputs_eco4 의 SDF/SPEF 는 2차 DRV ECO 뒤 RC 재추출 없이 쓰였을 수 있어 (SPEF 불일치 확인됨, §5.3)
##   extractRC 를 다시 한 뒤 SDF(max/min) 와 계층 netlist 를 새 이름으로 쓴다. 기존 파일은 덮어쓰지 않음.
## run in PNR_5NS_PADALL_RO_BF_HOLDOFF :
##   innovus -files ~/uart_work/eco4_gls/sdf_eco4.tcl -log log/sdf_eco4 -no_gui
restoreDesign ChipFinish_after_ECO4.dat uart_chip_top_allpad
setExtractRCMode -engine postRoute
extractRC
write_sdf -view FUNC_SS_WORST -recrem split outputs_eco4/uart_chip_top_allpad_eco4_max.sdf
write_sdf -view FUNC_FF_BEST  -recrem split outputs_eco4/uart_chip_top_allpad_eco4_min.sdf
saveNetlist outputs_eco4/uart_chip_top_allpad_eco4_hier.v
exit

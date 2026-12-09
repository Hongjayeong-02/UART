## Innovus : extract WORST / BEST SPEF from final DB (ChipFinish_after_ECO4)
## run in PNR_5NS_PADALL_RO_BF_HOLDOFF : innovus -files spef_eco4.tcl -log log/spef_eco4 -no_gui
restoreDesign ChipFinish_after_ECO4.dat uart_chip_top_allpad
setExtractRCMode -engine postRoute
extractRC
rcOut -spef outputs_eco4/uart_chip_top_allpad_eco4_worst.spef -rc_corner WORST
rcOut -spef outputs_eco4/uart_chip_top_allpad_eco4_best.spef  -rc_corner BEST
file mkdir rpt_signoff_eco4
report_timing -late  -max_paths 1 -path_type full_clock > rpt_signoff_eco4/innovus_setup.rpt
report_timing -early -max_paths 1 -path_type full_clock > rpt_signoff_eco4/innovus_hold.rpt
exit

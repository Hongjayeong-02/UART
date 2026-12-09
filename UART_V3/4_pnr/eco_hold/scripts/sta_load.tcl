## Output load sensitivity : 0.01 pF (SDC) vs 5 pF vs 10 pF
## run in PNR_5NS_PADALL_RO_BF_HOLDOFF : tempus -files sta_load.tcl -log log/tempus_load.log
read_design ChipFinish_after_ECO4.dat uart_chip_top_allpad
read_spef -rc_corner WORST outputs_eco4/uart_chip_top_allpad_eco4_worst.spef
read_spef -rc_corner BEST  outputs_eco4/uart_chip_top_allpad_eco4_best.spef
set_interactive_constraint_modes [all_constraint_modes -active]
set_propagated_clock [all_clocks]
file mkdir rpt_load

foreach ld {0.01 5 10} {
    set_load $ld [all_outputs]
    update_timing -full
    report_timing -late -to [all_outputs] -max_paths 5 -path_type summary > rpt_load/r2o_${ld}pF.rpt
    report_timing -late -to [all_outputs] -max_paths 1 -path_type full_clock > rpt_load/r2o_${ld}pF_path.rpt
    report_constraint -drv_violation_type max_transition -all_violators > rpt_load/tran_${ld}pF.rpt
    report_constraint -drv_violation_type max_capacitance -all_violators > rpt_load/cap_${ld}pF.rpt
    puts "LOAD_DONE $ld"
}
exit

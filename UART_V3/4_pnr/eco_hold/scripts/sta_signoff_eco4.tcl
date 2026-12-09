## Sign-off STA (Tempus) on final DB : ChipFinish_after_ECO4
## same flow as UART_V3/6_verify/sta_tempus (ChipFinish.dat)
## run in PNR_5NS_PADALL_RO_BF_HOLDOFF : tempus -files sta_signoff_eco4.tcl -log log/tempus_signoff_eco4.log
set DESIGN uart_chip_top_allpad
set RPT    rpt_signoff_eco4
file mkdir $RPT

read_design ChipFinish_after_ECO4.dat $DESIGN

## SPEF : DB may be saved without -rc -> read SPEF if present (outputs_eco4)
set fp [open $RPT/spef_used.txt w]
set w [glob -nocomplain outputs_eco4/*eco4_worst.spef]
set b [glob -nocomplain outputs_eco4/*eco4_best.spef]
if {[llength $w]} { read_spef -rc_corner WORST [lindex $w 0] ; puts $fp "WORST : [lindex $w 0]" } else { puts $fp "WORST : none" }
if {[llength $b]} { read_spef -rc_corner BEST  [lindex $b 0] ; puts $fp "BEST  : [lindex $b 0]" } else { puts $fp "BEST  : none" }
close $fp

set_interactive_constraint_modes [all_constraint_modes -active]
set_propagated_clock [all_clocks]
update_timing -full

check_timing                               > $RPT/check_timing.rpt
check_timing -verbose                      > $RPT/check_timing_v.rpt
report_annotated_parasitics                > $RPT/annot.rpt
report_analysis_coverage                   > $RPT/coverage.rpt
report_analysis_coverage -verbose untested > $RPT/cov_untested.rpt
report_analysis_summary                    > $RPT/summary.rpt
report_timing -late  -max_paths 5 -path_type full_clock > $RPT/setup.rpt
report_timing -early -max_paths 5 -path_type full_clock > $RPT/hold.rpt
report_constraint -all_violators           > $RPT/all_violators.rpt
exit

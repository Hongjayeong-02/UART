########################################
# Signoff STA (Tempus) : uart_v4_apb (UART V4 block, PCLK 10 ns / UART_CLK 20.833 ns, u80)
#   prerequisite (Innovus, once) : BEST SPEF, the chip flow writes WORST only
#     restoreDesign ChipFinish.dat uart_v4_apb ; setExtractRCMode -engine postRoute ; extractRC
#     rcOut -spef outputs/uart_v4_apb_best.spef -rc_corner BEST
#   run from the V4 P&R run directory (u80, the one holding ChipFinish.dat) :
#   tempus -files sta_tempus_v4.tcl |& tee sta_tempus_v4.log
#   Same flow as UART V3 6_verify/sta_tempus (book vol.2 ch.10 Practice 0).
#   The P&R DB is only read, never saved.
########################################
set DESIGN uart_v4_apb
set RPT    reports/sta_tempus
file mkdir $RPT

## 1. P&R DB
read_design ChipFinish.dat $DESIGN

## 2. Parasitics : DB was saved without RC, so read SPEF per RC corner
read_spef -rc_corner WORST outputs/${DESIGN}_worst.spef
read_spef -rc_corner BEST  outputs/${DESIGN}_best.spef

## 3. Propagated clock (otherwise ideal clock waveform)
set_interactive_constraint_modes [all_constraint_modes -active]
set_propagated_clock [all_clocks]
set_interactive_constraint_modes {}

## 4. Full timing update (SPEF annotation is applied here)
update_timing -full

## 5. Checks
check_timing                       > $RPT/check_timing.rpt
check_timing -verbose              > $RPT/check_timing_v.rpt
report_annotated_parasitics        > $RPT/annot.rpt
report_analysis_coverage           > $RPT/coverage.rpt
report_analysis_coverage -verbose untested > $RPT/cov_untested.rpt

## 6. Setup (late, SS_WORST) / Hold (early, FF_BEST)
report_timing -late  -max_paths 5 -path_type full_clock > $RPT/setup.rpt
report_timing -early -max_paths 5 -path_type full_clock > $RPT/hold.rpt
report_analysis_summary            > $RPT/summary.rpt

## 7. Clock-domain view : worst path per clock group
report_timing -late  -clock_from PCLK -clock_to PCLK  > $RPT/setup_pclk.rpt
report_timing -late  -clock_from UART_CLK -clock_to UART_CLK > $RPT/setup_uclk.rpt
report_timing -early -clock_from PCLK -clock_to PCLK  > $RPT/hold_pclk.rpt
report_timing -early -clock_from UART_CLK -clock_to UART_CLK > $RPT/hold_uclk.rpt

## 8. CDC paths (set_max_delay = shorter period, hold false path)
report_timing -late -clock_from PCLK  -clock_to UART_CLK > $RPT/cdc_p2u.rpt
report_timing -late -clock_from UART_CLK -clock_to PCLK  > $RPT/cdc_u2p.rpt

puts "STA_TEMPUS_DONE : see $RPT"

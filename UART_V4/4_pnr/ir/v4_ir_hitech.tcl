# V4 static IR on the class server (Voltus XL) : run inside the unpacked v4_ir_pkg folder
# run : voltus -no_gui -files v4_ir_hitech.tcl -log v4_ir_hitech
# <PDK> : set to the PDK path of the Voltus server (kept off GitHub)
set STD  <PDK>/std
set D    .
set TCH  $STD/qrc/std.tch
set LEFS [list $STD/lef/std_tech.lef $STD/lef/std_macro.lef]
if {![file exists $TCH]} { puts "IR_ERR PDK path wrong : $TCH" ; exit }

read_lib -lef $LEFS
read_view_definition v4_ir.mmmc.view
read_verilog $D/uart_v4_apb.v
set_top_module uart_v4_apb -ignore_undefined_cell
read_def $D/uart_v4_apb.def
read_spef -rc_corner WORST $D/uart_v4_apb_worst.spef

file mkdir $D/power
set_power_analysis_mode -reset
set_power_analysis_mode -method static -analysis_view FUNC_SS_WORST -corner max \
    -create_binary_db true -write_static_currents true -honor_negative_energy true -ignore_control_signals true
set_power_output_dir -reset
set_power_output_dir $D/power
set_default_switching_activity -reset
set_default_switching_activity -input_activity 0.2 -period 10.0
read_activity_file -reset
set_power -reset
report_power -rail_analysis_format VS -outfile $D/power/uart_v4_apb.rpt

if {![file exists pgv/techonly.cl]} {
    set_pg_library_mode -celltype techonly -default_area_cap 0.5 \
        -extraction_tech_file $TCH -power_pins {VDD 0.9} -ground_pins VSS
    generate_pg_library -output pgv
}
set_rail_analysis_mode -method static -power_switch_eco false -accuracy xd \
    -analysis_view FUNC_SS_WORST -power_grid_library pgv/techonly.cl \
    -enable_rlrp_analysis false -extraction_tech_file $TCH -vsrc_search_distance 50 \
    -ignore_shorts true -enable_manufacturing_effects false -report_via_current_direction false
set_pg_nets -net VDD -voltage 0.9 -threshold 0.81 -force
set_pg_nets -net VSS -voltage 0.0 -threshold 0.09 -force
set_rail_analysis_domain -name PD -pwrnets VDD -gndnets VSS

set_power_pads -reset
set_power_pads -net VDD -format xy -file $D/VDD.vsrc
set_power_pads -net VSS -format xy -file $D/VSS.vsrc
set_power_data -reset
set_power_data -format current -scale 1 $D/power/static_VDD.ptiavg
set_power_data -format current -scale 1 $D/power/static_VSS.ptiavg
analyze_rail -type domain -results_directory rail PD
puts "IR_RESULT v4 done : see rail"
exit

# V4 IR step 1 (Innovus, basic license OK) : netlist / DEF / SPEF + voltage source files
# run : cd ~/UART_V4/ir ; innovus -nowin -files v4_ir_make.tcl -log v4_ir_make
set OUT ir_v4
file mkdir $OUT
restoreDesign $env(HOME)/UART_V4/pnr/ChipFinish.dat uart_v4_apb
verifyConnectivity -type special -nets {VDD VSS} -error 1000 -report $OUT/pg_conn.rpt
setExtractRCMode -engine postRoute
extractRC
rcOut -spef $OUT/uart_v4_apb_worst.spef -rc_corner WORST
saveNetlist $OUT/uart_v4_apb.v
defOut -floorplan -netlist -routing $OUT/uart_v4_apb.def

# voltage source = centre of each Metal8 core-ring segment (left / right) : block has no PAD
proc ring_src {net fn} {
    set f [open $fn w]
    puts $f "*vsrc_name x y layer_name"
    set k 0
    foreach sw [dbGet [dbGet -p top.nets.name $net].sWires] {
        if {[string equal -nocase [dbGet $sw.shape] ring] && [dbGet $sw.layer.name] eq "Metal8"} {
            set b [lindex [dbGet $sw.box] 0]
            puts $f "${net}_$k [expr {([lindex $b 0] + [lindex $b 2]) / 2.0}] [expr {([lindex $b 1] + [lindex $b 3]) / 2.0}] Metal8"
            incr k
        }
    }
    close $f
    return $k
}
puts "IR_SRC VDD [ring_src VDD $OUT/VDD.vsrc] VSS [ring_src VSS $OUT/VSS.vsrc]"
puts "IR_SRC die [dbGet top.fPlan.box] core [dbGet top.fPlan.coreBox]"
puts "IR_MAKE DONE"
exit

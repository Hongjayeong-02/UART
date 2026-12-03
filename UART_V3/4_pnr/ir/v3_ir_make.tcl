# V3 IR step 1 (work server, Innovus basic OK) : uart_chip_top_allpad ChipFinish_after_ECO4
# run : cd ~/PROJ1/proj1_make/TOP/PNR/PNR_5NS_PADALL_RO_BF_HOLDOFF ; innovus -nowin -files v3_ir_make.tcl -log v3_ir_make
# = PROJ2 ir_make.tcl + pad_swire_probe.tcl : netlist / DEF / SPEF + vsrc at core power PAD inner edge
set OUT v3_ir_pkg
file mkdir $OUT
restoreDesign ChipFinish_after_ECO4.dat uart_chip_top_allpad
verifyConnectivity -type special -nets {VDD VSS} -error 1000 -report $OUT/pg_conn.rpt
setExtractRCMode -engine postRoute
extractRC
rcOut -spef $OUT/uart_chip_top_allpad_worst.spef -rc_corner WORST
saveNetlist $OUT/uart_chip_top_allpad.v
defOut -floorplan -netlist -routing $OUT/uart_chip_top_allpad.def

set die [lindex [dbGet top.fPlan.box] 0]
set cx [expr {([lindex $die 0] + [lindex $die 2]) / 2.0}]
set cy [expr {([lindex $die 1] + [lindex $die 3]) / 2.0}]
set fp [open $OUT/pad_swires.txt w]
foreach {net pads} {VDD {PVDD_L PVDD_R} VSS {PVSS_L PVSS_R}} {
    set f [open $OUT/$net.vsrc w]
    puts $f "*vsrc_name x y layer_name"
    foreach p $pads {
        set b [lindex [dbGet [dbGet -p top.insts.name $p].box] 0]
        lassign $b x1 y1 x2 y2
        set px [expr {($x1 + $x2) / 2.0}] ; set py [expr {($y1 + $y2) / 2.0}]
        # inner edge (side facing the die centre) and a thin search strip on it
        if {abs($px - $cx) > abs($py - $cy)} {
            set ex [expr {$px < $cx ? $x2 : $x1}] ; set ey $py
            set area [list [expr {$ex - 2}] $y1 [expr {$ex + 2}] $y2]
        } else {
            set ey [expr {$py < $cy ? $y2 : $y1}] ; set ex $px
            set area [list $x1 [expr {$ey - 2}] $x2 [expr {$ey + 2}]]
        }
        set lay "" ; set wy $ey ; set wx $ex
        foreach w [dbQuery -area $area -objType sWire] {
            if {[dbGet $w.net.name] ne $net} continue
            set wb [lindex [dbGet $w.box] 0]
            puts $fp "$p $net [dbGet $w.shape] [dbGet $w.layer.name] $wb"
            if {$lay eq ""} {
                set lay [dbGet $w.layer.name]
                if {abs($px - $cx) > abs($py - $cy)} { set wy [expr {([lindex $wb 1] + [lindex $wb 3]) / 2.0}] } else { set wx [expr {([lindex $wb 0] + [lindex $wb 2]) / 2.0}] }
            }
        }
        if {$lay eq ""} { puts "IR_ERR no $net swire at $p inner edge" ; set lay Metal3 }
        puts $f "${p} $wx $wy $lay"
        puts "IR_SRC $p $net $wx $wy $lay"
    }
    close $f
}
close $fp
puts "IR_SRC die $die core [dbGet top.fPlan.coreBox]"
puts "IR_MAKE DONE"
exit

# Invoke: vivado -mode batch -source fpga/build.tcl
set script_dir [file dirname [file normalize [info script]]]
set root [file dirname $script_dir]
set out [file join $script_dir build]
file mkdir $out
read_verilog -sv [glob [file join $root rtl *.sv]]
read_verilog -sv [file join $script_dir nexys_a7_top.sv]
read_xdc [file join $script_dir nexys_a7_100t.xdc]
synth_design -top nexys_a7_top -part xc7a100tcsg324-1
opt_design
place_design
route_design
report_utilization -file [file join $out utilization.rpt]
report_timing_summary -delay_type min_max -report_unconstrained -file [file join $out timing.rpt]
report_drc -file [file join $out drc.rpt]
check_timing -verbose -file [file join $out check_timing.rpt]
write_checkpoint -force [file join $out routed.dcp]
foreach delay {max min} {
    set path [get_timing_paths -delay_type $delay -max_paths 1]
    if {[llength $path] == 0 || [get_property SLACK $path] < 0} {
        error "Missing or negative $delay timing; inspect reports before programming"
    }
}
# I/O timing and unconstrained paths still need manual report review.
write_bitstream -force [file join $out matrix.bit]

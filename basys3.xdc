#=====================================================================
# basys3.xdc
# Constraints for traffic_top_basys3 on the Digilent Basys 3.
# Device: xc7a35tcpg236-1
#
# Pin assignments follow the Digilent Basys 3 master XDC. Only the pins
# this design actually uses are declared; everything else is left out
# rather than commented out, so an accidental port rename fails loudly
# at implementation instead of silently binding to the wrong ball.
#=====================================================================

#---------------------------------------------------------------------
# Clock: 100 MHz oscillator
#---------------------------------------------------------------------
set_property -dict { PACKAGE_PIN W5  IOSTANDARD LVCMOS33 } [get_ports clk]
create_clock -add -name sys_clk_pin -period 10.000 -waveform {0.000 5.000} \
             [get_ports clk]

#---------------------------------------------------------------------
# Slide switches
#   sw[11:0]  vehicle detector loops
#               sw[2:0]   north  S1 / S2 / S3
#               sw[5:3]   south  S1 / S2 / S3
#               sw[8:6]   east   S1 / S2 / S3
#               sw[11:9]  west   S1 / S2 / S3
#   sw[14:12] spare
#   sw[15]    conflict monitor trip -> forces the fault state
#---------------------------------------------------------------------
set_property -dict { PACKAGE_PIN V17 IOSTANDARD LVCMOS33 } [get_ports {sw[0]}]
set_property -dict { PACKAGE_PIN V16 IOSTANDARD LVCMOS33 } [get_ports {sw[1]}]
set_property -dict { PACKAGE_PIN W16 IOSTANDARD LVCMOS33 } [get_ports {sw[2]}]
set_property -dict { PACKAGE_PIN W17 IOSTANDARD LVCMOS33 } [get_ports {sw[3]}]
set_property -dict { PACKAGE_PIN W15 IOSTANDARD LVCMOS33 } [get_ports {sw[4]}]
set_property -dict { PACKAGE_PIN V15 IOSTANDARD LVCMOS33 } [get_ports {sw[5]}]
set_property -dict { PACKAGE_PIN W14 IOSTANDARD LVCMOS33 } [get_ports {sw[6]}]
set_property -dict { PACKAGE_PIN W13 IOSTANDARD LVCMOS33 } [get_ports {sw[7]}]
set_property -dict { PACKAGE_PIN V2  IOSTANDARD LVCMOS33 } [get_ports {sw[8]}]
set_property -dict { PACKAGE_PIN T3  IOSTANDARD LVCMOS33 } [get_ports {sw[9]}]
set_property -dict { PACKAGE_PIN T2  IOSTANDARD LVCMOS33 } [get_ports {sw[10]}]
set_property -dict { PACKAGE_PIN R3  IOSTANDARD LVCMOS33 } [get_ports {sw[11]}]
set_property -dict { PACKAGE_PIN W2  IOSTANDARD LVCMOS33 } [get_ports {sw[12]}]
set_property -dict { PACKAGE_PIN U1  IOSTANDARD LVCMOS33 } [get_ports {sw[13]}]
set_property -dict { PACKAGE_PIN T1  IOSTANDARD LVCMOS33 } [get_ports {sw[14]}]
set_property -dict { PACKAGE_PIN R2  IOSTANDARD LVCMOS33 } [get_ports {sw[15]}]

#---------------------------------------------------------------------
# LEDs
#   led[2:0]   north-south lamp  {green, yellow, red}
#   led[5:3]   east-west lamp    {green, yellow, red}
#   led[6]     north-south walk
#   led[7]     east-west walk
#   led[10:8]  current state number
#   led[14:11] low nibble of the rolling green target
#   led[15]    fault
#---------------------------------------------------------------------
set_property -dict { PACKAGE_PIN U16 IOSTANDARD LVCMOS33 } [get_ports {led[0]}]
set_property -dict { PACKAGE_PIN E19 IOSTANDARD LVCMOS33 } [get_ports {led[1]}]
set_property -dict { PACKAGE_PIN U19 IOSTANDARD LVCMOS33 } [get_ports {led[2]}]
set_property -dict { PACKAGE_PIN V19 IOSTANDARD LVCMOS33 } [get_ports {led[3]}]
set_property -dict { PACKAGE_PIN W18 IOSTANDARD LVCMOS33 } [get_ports {led[4]}]
set_property -dict { PACKAGE_PIN U15 IOSTANDARD LVCMOS33 } [get_ports {led[5]}]
set_property -dict { PACKAGE_PIN U14 IOSTANDARD LVCMOS33 } [get_ports {led[6]}]
set_property -dict { PACKAGE_PIN V14 IOSTANDARD LVCMOS33 } [get_ports {led[7]}]
set_property -dict { PACKAGE_PIN V13 IOSTANDARD LVCMOS33 } [get_ports {led[8]}]
set_property -dict { PACKAGE_PIN V3  IOSTANDARD LVCMOS33 } [get_ports {led[9]}]
set_property -dict { PACKAGE_PIN W3  IOSTANDARD LVCMOS33 } [get_ports {led[10]}]
set_property -dict { PACKAGE_PIN U3  IOSTANDARD LVCMOS33 } [get_ports {led[11]}]
set_property -dict { PACKAGE_PIN P3  IOSTANDARD LVCMOS33 } [get_ports {led[12]}]
set_property -dict { PACKAGE_PIN N3  IOSTANDARD LVCMOS33 } [get_ports {led[13]}]
set_property -dict { PACKAGE_PIN P1  IOSTANDARD LVCMOS33 } [get_ports {led[14]}]
set_property -dict { PACKAGE_PIN L1  IOSTANDARD LVCMOS33 } [get_ports {led[15]}]

#---------------------------------------------------------------------
# Seven-segment display, active low
# seg is ordered {g, f, e, d, c, b, a}, so seg[0] is segment a.
#---------------------------------------------------------------------
set_property -dict { PACKAGE_PIN W7  IOSTANDARD LVCMOS33 } [get_ports {seg[0]}]
set_property -dict { PACKAGE_PIN W6  IOSTANDARD LVCMOS33 } [get_ports {seg[1]}]
set_property -dict { PACKAGE_PIN U8  IOSTANDARD LVCMOS33 } [get_ports {seg[2]}]
set_property -dict { PACKAGE_PIN V8  IOSTANDARD LVCMOS33 } [get_ports {seg[3]}]
set_property -dict { PACKAGE_PIN U5  IOSTANDARD LVCMOS33 } [get_ports {seg[4]}]
set_property -dict { PACKAGE_PIN V5  IOSTANDARD LVCMOS33 } [get_ports {seg[5]}]
set_property -dict { PACKAGE_PIN U7  IOSTANDARD LVCMOS33 } [get_ports {seg[6]}]
set_property -dict { PACKAGE_PIN V7  IOSTANDARD LVCMOS33 } [get_ports dp]

set_property -dict { PACKAGE_PIN U2  IOSTANDARD LVCMOS33 } [get_ports {an[0]}]
set_property -dict { PACKAGE_PIN U4  IOSTANDARD LVCMOS33 } [get_ports {an[1]}]
set_property -dict { PACKAGE_PIN V4  IOSTANDARD LVCMOS33 } [get_ports {an[2]}]
set_property -dict { PACKAGE_PIN W4  IOSTANDARD LVCMOS33 } [get_ports {an[3]}]

#---------------------------------------------------------------------
# Pushbuttons
#   btnC  reset (active high on the board, inverted inside the design)
#   btnU  north pedestrian call
#   btnD  south pedestrian call
#   btnL  west  pedestrian call
#   btnR  east  pedestrian call
#---------------------------------------------------------------------
set_property -dict { PACKAGE_PIN U18 IOSTANDARD LVCMOS33 } [get_ports btnC]
set_property -dict { PACKAGE_PIN T18 IOSTANDARD LVCMOS33 } [get_ports btnU]
set_property -dict { PACKAGE_PIN U17 IOSTANDARD LVCMOS33 } [get_ports btnD]
set_property -dict { PACKAGE_PIN W19 IOSTANDARD LVCMOS33 } [get_ports btnL]
set_property -dict { PACKAGE_PIN T17 IOSTANDARD LVCMOS33 } [get_ports btnR]

#---------------------------------------------------------------------
# I/O timing
#
# Every input is asynchronous and lands on a synchroniser or debouncer
# inside the design, so there is no meaningful setup/hold relationship
# to the system clock. Cutting them keeps the timing report free of
# unconstrained-path noise that would otherwise hide a real violation.
#
# The outputs drive LEDs and a scanned display at kilohertz rates, so
# their timing is likewise irrelevant.
#---------------------------------------------------------------------
set_false_path -from [get_ports {sw[*]}]
set_false_path -from [get_ports {btnC btnU btnD btnL btnR}]
set_false_path -to   [get_ports {led[*]}]
set_false_path -to   [get_ports {seg[*]}]
set_false_path -to   [get_ports {an[*]}]
set_false_path -to   [get_ports dp]

#---------------------------------------------------------------------
# Synchroniser hygiene
#
# ASYNC_REG keeps each synchroniser pair in adjacent flops so the tools
# cannot optimise or relocate them, which is what makes the two-flop
# chain actually buy MTBF rather than just look like it does.
#---------------------------------------------------------------------
set_property ASYNC_REG TRUE [get_cells -hier -filter {NAME =~ *sync_q_reg*}]
set_property ASYNC_REG TRUE [get_cells -hier -filter {NAME =~ *rst_sync_q_reg*}]
set_property ASYNC_REG TRUE [get_cells -hier -filter {NAME =~ *sw_meta_q_reg*}]
set_property ASYNC_REG TRUE [get_cells -hier -filter {NAME =~ *fault_sync_q_reg*}]

#---------------------------------------------------------------------
# Configuration
#---------------------------------------------------------------------
set_property CFGBVS VCCO        [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE      [current_design]
set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 4      [current_design]
set_property CONFIG_MODE SPIx4                    [current_design]

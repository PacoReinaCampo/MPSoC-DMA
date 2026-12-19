###################################################################################
##                                            __ _      _     _                  ##
##                                           / _(_)    | |   | |                 ##
##                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |                 ##
##               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |                 ##
##              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |                 ##
##               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|                 ##
##                  | |                                                          ##
##                  |_|                                                          ##
##                                                                               ##
##                                                                               ##
##              MPSoC-DMA CPU                                                    ##
##              Synthesis Test Makefile                                          ##
##                                                                               ##
###################################################################################

###################################################################################
##                                                                               ##
## Copyright (c) 2018-2019 by the author(s)                                      ##
##                                                                               ##
## Permission is hereby granted, free of charge, to any person obtaining a copy  ##
## of this software and associated documentation files (the "Software"), to deal ##
## in the Software without restriction, including without limitation the rights  ##
## to use, copy, modify, merge, publish, distribute, sublicense, and/or sell     ##
## copies of the Software, and to permit persons to whom the Software is         ##
## furnished to do so, subject to the following conditions:                      ##
##                                                                               ##
## The above copyright notice and this permission notice shall be included in    ##
## all copies or substantial portions of the Software.                           ##
##                                                                               ##
## THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR    ##
## IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,      ##
## FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE   ##
## AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER        ##
## LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, ##
## OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN     ##
## THE SOFTWARE.                                                                 ##
##                                                                               ##
## ============================================================================= ##
## Author(s):                                                                    ##
##   Francisco Javier Reina Campo <pacoreinacampo@queenfield.tech>               ##
##                                                                               ##
###################################################################################

# Package the APB4 peripheral and its RTL sources.
set script_dir [file dirname [file normalize [info script]]]
set ip_dir [file normalize $script_dir/../ip]
set rtl_dir [file normalize $script_dir/../../../../../rtl]

set sources [list \
  $rtl_dir/verilog/code/pkg/core/peripheral_dma_pkg.sv \
  $rtl_dir/verilog/code/core/peripheral_arbiter_rr.sv \
  $rtl_dir/verilog/code/core/peripheral_dma_packet_buffer.sv \
  $rtl_dir/verilog/code/core/peripheral_dma_request_table.sv \
  $rtl_dir/verilog/code/core/peripheral_dma_initiator_nocreq.sv \
  $rtl_dir/verilog/code/peripheral/apb4/peripheral_dma_interface_apb4.sv \
  $rtl_dir/verilog/code/peripheral/apb4/peripheral_dma_initiator_req_apb4.sv \
  $rtl_dir/verilog/code/peripheral/apb4/peripheral_dma_initiator_nocres_apb4.sv \
  $rtl_dir/verilog/code/peripheral/apb4/peripheral_dma_initiator_apb4.sv \
  $rtl_dir/verilog/code/peripheral/apb4/peripheral_dma_target_apb4.sv \
  $rtl_dir/verilog/code/peripheral/apb4/peripheral_dma_top_apb4.sv]

file mkdir $ip_dir/src
set top peripheral_dma_apb4_verilog

create_project -in_memory -part xc7z020clg484-1
set_property target_language Verilog [current_project]
set_property ip_repo_paths [list $ip_dir/interfaces] [current_project]
update_ip_catalog

foreach source_file $sources {
  file copy -force $source_file $ip_dir/src
  add_files -norecurse $ip_dir/src/[file tail $source_file]
}
add_files -norecurse $ip_dir/src/$top.v
set_property top $top [current_fileset]
update_compile_order -fileset sources_1

ipx::package_project -root_dir $ip_dir -vendor queenfield.tech -library peripheral -taxonomy /UserIP -force_update_compile_order -force
set core [ipx::current_core]
set_property name $top $core
set_property display_name {MPSoC DMA APB4 (Verilog)} $core
set_property description {DMA with APB4 interfaces} $core

# Replace inferred interfaces with the exact port maps of this configuration.
foreach item [ipx::get_bus_interfaces -of_objects $core] {
  ipx::remove_bus_interface [get_property name $item] $core
}
foreach item [ipx::get_memory_maps -of_objects $core] {
  ipx::remove_memory_map [get_property name $item] $core
}
foreach item [ipx::get_address_spaces -of_objects $core] {
  ipx::remove_address_space [get_property name $item] $core
}

foreach name {s_apb4} {
  set bus [ipx::add_bus_interface $name $core]
  set_property bus_type_vlnv xilinx.com:interface:apb:1.0 $bus
  set_property abstraction_type_vlnv queenfield.tech:interface:apb4_rtl:1.0 $bus
  set_property interface_mode slave $bus
  foreach {logical physical} {
    PSEL            psel
    PENABLE         penable
    PADDR           paddr
    PWRITE          pwrite
    PWDATA          pwdata
    PSTRB           pstrb
    PPROT           pprot
    PRDATA          prdata
    PREADY          pready
    PSLVERR         pslverr
  } {
    set_property physical_name ${name}_$physical [ipx::add_port_map $logical $bus]
  }
  set map [ipx::add_memory_map $name $core]
  set_property slave_memory_map_ref $name $bus
  set block [ipx::add_address_block reg0 $map]
  set_property base_address 0 $block
  set_property width 32 $block
  set_property range 4096 $block
}

foreach name {m_apb4} {
  set bus [ipx::add_bus_interface $name $core]
  set_property bus_type_vlnv xilinx.com:interface:apb:1.0 $bus
  set_property abstraction_type_vlnv queenfield.tech:interface:apb4_rtl:1.0 $bus
  set_property interface_mode master $bus
  foreach {logical physical} {
    PSEL            psel
    PENABLE         penable
    PADDR           paddr
    PWRITE          pwrite
    PWDATA          pwdata
    PSTRB           pstrb
    PPROT           pprot
    PRDATA          prdata
    PREADY          pready
    PSLVERR         pslverr
  } {
    set_property physical_name ${name}_$physical [ipx::add_port_map $logical $bus]
  }
  set space [ipx::add_address_space $name $core]
  set_property master_address_space_ref $name $bus
  set_property width 32 $space
  set_property range 4294967296 $space
}

set reset [ipx::add_bus_interface rst $core]
set_property bus_type_vlnv xilinx.com:signal:reset:1.0 $reset
set_property abstraction_type_vlnv xilinx.com:signal:reset_rtl:1.0 $reset
set_property interface_mode slave $reset
set_property physical_name rst [ipx::add_port_map RST $reset]
set_property value ACTIVE_HIGH [ipx::add_bus_parameter POLARITY $reset]

set clock [ipx::add_bus_interface clk $core]
set_property bus_type_vlnv xilinx.com:signal:clock:1.0 $clock
set_property abstraction_type_vlnv xilinx.com:signal:clock_rtl:1.0 $clock
set_property interface_mode slave $clock
set_property physical_name clk [ipx::add_port_map CLK $clock]
set_property value m_apb4:s_apb4 [ipx::add_bus_parameter ASSOCIATED_BUSIF $clock]
set_property value rst [ipx::add_bus_parameter ASSOCIATED_RESET $clock]

ipx::create_xgui_files $core
ipx::update_checksums $core
ipx::check_integrity $core
ipx::save_core $core
close_project

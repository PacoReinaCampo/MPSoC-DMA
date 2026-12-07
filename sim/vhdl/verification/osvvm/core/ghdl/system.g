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
##              Peripheral for MPSoC                                             ##
##              Multi-Processor System on Chip                                   ##
##                                                                               ##
###################################################################################

###################################################################################
##                                                                               ##
## Copyright (c) 2015-2025 by the author(s)                                      ##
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
##   Paco Reina Campo <pacoreinacampo@queenfield.tech>                           ##
##                                                                               ##
###################################################################################

set -e
ghdl -a --std=08 --work=osvvm --workdir=osvvm ../../../../../../verification/osvvm/src/OsvvmScriptSettingsPkg.vhd
ghdl -a --std=08 --work=osvvm --workdir=osvvm ../../../../../../verification/osvvm/src/OsvvmScriptSettingsPkg_default.vhd
ghdl -a --std=08 --work=osvvm --workdir=osvvm ../../../../../../verification/osvvm/src/TextUtilPkg.vhd
ghdl -a --std=08 --work=osvvm --workdir=osvvm ../../../../../../verification/osvvm/src/ResolutionPkg.vhd
ghdl -a --std=08 --work=osvvm --workdir=osvvm ../../../../../../verification/osvvm/src/NamePkg.vhd
ghdl -a --std=08 --work=osvvm --workdir=osvvm ../../../../../../verification/osvvm/src/OsvvmGlobalPkg.vhd
ghdl -a --std=08 --work=osvvm --workdir=osvvm ../../../../../../verification/osvvm/src/VendorCovApiPkg.vhd
ghdl -a --std=08 --work=osvvm --workdir=osvvm ../../../../../../verification/osvvm/src/TranscriptPkg.vhd
ghdl -a --std=08 --work=osvvm --workdir=osvvm ../../../../../../verification/osvvm/src/AlertLogPkg.vhd
ghdl -a --std=08 --work=osvvm --workdir=osvvm ../../../../../../verification/osvvm/src/NameStorePkg.vhd
ghdl -a --std=08 --work=osvvm --workdir=osvvm ../../../../../../verification/osvvm/src/MessageListPkg.vhd
ghdl -a --std=08 --work=osvvm --workdir=osvvm ../../../../../../verification/osvvm/src/SortListPkg_int.vhd
ghdl -a --std=08 --work=osvvm --workdir=osvvm ../../../../../../verification/osvvm/src/RandomBasePkg.vhd
ghdl -a --std=08 --work=osvvm --workdir=osvvm ../../../../../../verification/osvvm/src/RandomPkg.vhd
ghdl -a --std=08 --work=osvvm --workdir=osvvm ../../../../../../verification/osvvm/src/RandomProcedurePkg.vhd
ghdl -a --std=08 --work=osvvm --workdir=osvvm ../../../../../../verification/osvvm/src/CoveragePkg.vhd
ghdl -a --std=08 -Posvvm ../../../../../../rtl/vhdl/code/pkg/core/vhdl_pkg.vhd
ghdl -a --std=08 -Posvvm ../../../../../../rtl/vhdl/code/pkg/core/peripheral_dma_pkg.vhd
ghdl -a --std=08 -Posvvm ../../../../../../rtl/vhdl/code/core/peripheral_arbiter_rr.vhd
ghdl -a --std=08 -Posvvm ../../../../../../rtl/vhdl/code/core/peripheral_dma_packet_buffer.vhd
ghdl -a --std=08 -Posvvm ../../../../../../rtl/vhdl/code/core/peripheral_dma_request_table.vhd
ghdl -a --std=08 -Posvvm ../../../../../../rtl/vhdl/code/core/peripheral_dma_initiator_nocreq.vhd
ghdl -a --std=08 -Posvvm ../../../../../../verification/osvvm/application/core/peripheral_dma_core_dut.vhd
ghdl -a --std=08 -Posvvm ../../../../../../verification/osvvm/application/core/peripheral_dma_core_design.vhd
ghdl -a --std=08 -Posvvm ../../../../../../verification/osvvm/library/core/peripheral_dma_vector_pkg.vhd
ghdl -a --std=08 -Posvvm ../../../../../../verification/osvvm/library/core/peripheral_dma_coverage_pkg.vhd
ghdl -a --std=08 -Posvvm ../../../../../../verification/osvvm/library/core/peripheral_dma_core_testbench.vhd

--------------------------------------------------------------------------------
--                                            __ _      _     _               --

--                                           / _(_)    | |   | |              --
--                __ _ _   _  ___  ___ _ __ | |_ _  ___| | __| |              --
--               / _` | | | |/ _ \/ _ \ '_ \|  _| |/ _ \ |/ _` |              --
--              | (_| | |_| |  __/  __/ | | | | | |  __/ | (_| |              --
--               \__, |\__,_|\___|\___|_| |_|_| |_|\___|_|\__,_|              --
--                  | |                                                       --
--                  |_|                                                       --
--                                                                            --
--                                                                            --
--              MPSoC-RISCV CPU                                               --
--              Direct Access Memory Interface                                --
--              Core Verification DUT Wrapper                                 --
--                                                                            --
--------------------------------------------------------------------------------
-- Copyright (c) 2018-2019 by the author(s)
--
-- Permission is hereby granted, free of charge, to any person obtaining a copy
-- of this software and associated documentation files (the "Software"), to deal
-- in the Software without restriction, including without limitation the rights
-- to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
-- copies of the Software, and to permit persons to whom the Software is
-- furnished to do so, subject to the following conditions:
--
-- The above copyright notice and this permission notice shall be included in
-- all copies or substantial portions of the Software.
--
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
-- IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
-- FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
-- AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
-- LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
-- OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
-- THE SOFTWARE.
--
--------------------------------------------------------------------------------
-- Author(s):
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use work.vhdl_pkg.all;
  use work.peripheral_dma_pkg.all;

-- Expose four DMA core units through a packed vector interface.

entity peripheral_dma_vector_design is
  port (
    -- Clock and control signals for packed vector stimulus.
    clk      : in    std_logic;
    rst      : in    std_logic;
    unit_id  : in    std_logic_vector(2 downto 0);
    stimulus : in    std_logic_vector(95 downto 0);
    response : out   std_logic_vector(95 downto 0)
  );
end peripheral_dma_vector_design;

-- Use the low two unit ID bits to select one packed response.

architecture rtl of peripheral_dma_vector_design is

  -- Packed response from each selectable DMA core.

  type answer_array_t is array (0 to 3) of std_logic_vector(95 downto 0);

  -- One response per unit before selection.
  signal answers : answer_array_t;

begin

  response <= answers(to_integer(unsigned(unit_id(1 downto 0))));

  blk_arbiter : block

    -- Round-robin grant packed into the low response bits.
    signal nxt_gnt : std_logic_vector(3 downto 0);

  begin

    answers(0) <= (95 downto 4 => '0') & nxt_gnt;
    -- Select the next grant from four requests and the previous grant.
    u_dut : entity work.peripheral_arbiter_rr
      generic map (N => 4)
      port map (
        req     => stimulus(3 downto 0),
        en      => stimulus(4),
        gnt     => stimulus(11 downto 8),
        nxt_gnt => nxt_gnt
      );

  end block blk_arbiter;

  blk_packet_buffer : block

    -- Buffered flits and packet flow control.
    signal out_flit  : std_logic_vector(33 downto 0);
    signal out_valid : std_logic;
    signal in_ready  : std_logic;
    signal out_size  : std_logic_vector(4 downto 0);

  begin

    answers(1) <= (95 downto 41 => '0') & out_size & in_ready & out_valid & out_flit;
    -- Exercise simultaneous packet input and output flow control.
    u_dut : entity work.peripheral_dma_packet_buffer
      generic map (
        DATA_WIDTH => 32,
        FLIT_WIDTH => 34,
        FIFO_DEPTH => 16,
        SIZE_WIDTH => 5
      )
      port map (
        clk       => clk,
        rst       => rst,
        in_flit   => stimulus(33 downto 0),
        in_valid  => stimulus(34),
        in_ready  => in_ready,
        out_flit  => out_flit,
        out_valid => out_valid,
        out_ready => stimulus(35),
        out_size  => out_size
      );

  end block blk_packet_buffer;

  blk_request_table : block

    -- Packed observations from the selected core.
    signal if_write_req  : std_logic_vector(DMA_REQUEST_WIDTH - 1 downto 0);
    signal ctrl_read_req : std_logic_vector(DMA_REQUEST_WIDTH - 1 downto 0);
    signal valid         : std_logic_vector(3 downto 0);
    signal done          : std_logic_vector(3 downto 0);
    signal irq           : std_logic_vector(3 downto 0);

  begin

    if_write_req <= '0' & stimulus(31 downto 0) & stimulus(31 downto 0) &
                    stimulus(4 downto 0) & stimulus(31 downto 0) & stimulus(0);
    answers(2)   <= (95 downto 82 => '0') &
    irq &
    done &
    valid &
    ctrl_read_req(DMA_REQFIELD_DIR) &
    ctrl_read_req(DMA_REQFIELD_RTILE_MSB downto DMA_REQFIELD_RTILE_LSB) &
    ctrl_read_req(DMA_REQFIELD_SIZE_MSB downto DMA_REQFIELD_SIZE_LSB) &
    ctrl_read_req(DMA_REQFIELD_RADDR_MSB downto DMA_REQFIELD_RADDR_LSB);
    -- Expose entry status and interrupt flags from the four-entry table.
    u_dut : entity work.peripheral_dma_request_table
      generic map (
        TABLE_ENTRIES          => 4,
        TABLE_ENTRIES_PTRWIDTH => 2,
        GENERATE_INTERRUPT     => 1
      )
      port map (
        clk             => clk,
        rst             => rst,
        if_write_req    => if_write_req,
        if_write_pos    => stimulus(33 downto 32),
        if_write_select => stimulus(38 downto 34),
        if_write_en     => stimulus(39),
        if_valid_pos    => stimulus(41 downto 40),
        if_valid_set    => stimulus(42),
        if_valid_en     => stimulus(43),
        if_validrd_en   => stimulus(44),
        ctrl_read_req   => ctrl_read_req,
        ctrl_read_pos   => stimulus(46 downto 45),
        ctrl_done_pos   => stimulus(48 downto 47),
        ctrl_done_en    => stimulus(49),
        valid           => valid,
        done            => done,
        irq             => irq
      );

  end block blk_request_table;

  blk_noc_request : block
    -- Packet output, request descriptor and local read controls.
    signal noc_out_flit   : std_logic_vector(FLIT_WIDTH - 1 downto 0);
    signal noc_out_valid  : std_logic;
    signal ctrl_read_pos  : std_logic_vector(1 downto 0);
    signal req_start      : std_logic;
    signal req_laddr      : std_logic_vector(31 downto 0);
    signal req_data_ready : std_logic;
    signal req_is_l2r     : std_logic;
    signal req_size       : std_logic_vector(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0);
    signal ctrl_read_req  : std_logic_vector(DMA_REQUEST_WIDTH - 1 downto 0);

  begin

    ctrl_read_req <= '0' & x"00000100" & x"00000002" & "00001" & x"00000200" & stimulus(41);
    answers(3)    <= (95 downto 70 => '0') &
    req_size &
    req_data_ready &
    req_is_l2r &
    req_start &
    ctrl_read_pos &
    noc_out_valid &
    noc_out_flit;
    -- Convert the selected transfer descriptor to outgoing request flits.
    u_dut : entity work.peripheral_dma_initiator_nocreq
      generic map (
        ADDR_WIDTH             => 32,
        DATA_WIDTH             => 32,
        TABLE_ENTRIES          => 4,
        TABLE_ENTRIES_PTRWIDTH => 2,
        TILEID                 => 0,
        NOC_PACKET_SIZE        => 16
      )
      port map (
        clk            => clk,
        rst            => rst,
        noc_out_flit   => noc_out_flit,
        noc_out_valid  => noc_out_valid,
        noc_out_ready  => stimulus(33),
        ctrl_read_pos  => ctrl_read_pos,
        ctrl_read_req  => ctrl_read_req,
        valid          => stimulus(37 downto 34),
        ctrl_done_pos  => stimulus(39 downto 38),
        ctrl_done_en   => stimulus(40),
        req_start      => req_start,
        req_laddr      => req_laddr,
        req_data_valid => stimulus(32),
        req_data_ready => req_data_ready,
        req_data       => stimulus(31 downto 0),
        req_is_l2r     => req_is_l2r,
        req_size       => req_size
      );

  end block blk_noc_request;

end rtl;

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
--              TileLink UL Bus Interface                                     --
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
--   Michael Tempelmeier <michael.tempelmeier@tum.de>
--   Stefan Wallentowitz <stefan@wallentowitz.de>
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use ieee.math_real.all;
  use work.vhdl_pkg.all;
  use work.peripheral_dma_pkg.all;
  use work.peripheral_tl_pkg.all;

-- Connect the DMA request table, network and TileLink interfaces.

entity peripheral_dma_top_tl is
  generic (
    -- Data path widths and transfer configuration.
    ADDR_WIDTH : integer := 32;
    DATA_WIDTH : integer := 32;

    -- Request table capacity and index sizing.
    TABLE_ENTRIES          : integer := 4;
    TABLE_ENTRIES_PTRWIDTH : integer := integer(log2(real(4)));
    TILEID                 : integer := 0;
    NOC_PACKET_SIZE        : integer := 16;
    GENERATE_INTERRUPT     : integer := 1
  );
  port (
    -- Clock and reset for this interface.
    clk : in    std_logic;
    rst : in    std_logic;

    -- Incoming request flits and flow control.
    noc_in_req_flit  : in    std_logic_vector(FLIT_WIDTH - 1 downto 0);
    noc_in_req_valid : in    std_logic;
    noc_in_req_ready : out   std_logic;

    -- Incoming response flits and flow control.
    noc_in_res_flit  : in    std_logic_vector(FLIT_WIDTH - 1 downto 0);
    noc_in_res_valid : in    std_logic;
    noc_in_res_ready : out   std_logic;

    -- Outgoing request flits and flow control.
    noc_out_req_flit  : out   std_logic_vector(FLIT_WIDTH - 1 downto 0);
    noc_out_req_valid : out   std_logic;
    noc_out_req_ready : in    std_logic;

    -- Outgoing response flits and flow control.
    noc_out_res_flit  : out   std_logic_vector(FLIT_WIDTH - 1 downto 0);
    noc_out_res_valid : out   std_logic;
    noc_out_res_ready : in    std_logic;

    -- TileLink UL Slave Interface (DMA Configuration)
    tl_if_a_opcode  : in    std_logic_vector(2 downto 0);
    tl_if_a_param   : in    std_logic_vector(2 downto 0);
    tl_if_a_size    : in    std_logic_vector(TL_SZW - 1 downto 0);
    tl_if_a_source  : in    std_logic_vector(TL_SRCW - 1 downto 0);
    tl_if_a_address : in    std_logic_vector(ADDR_WIDTH - 1 downto 0);
    tl_if_a_mask    : in    std_logic_vector(TL_DBW - 1 downto 0);
    tl_if_a_data    : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    tl_if_a_corrupt : in    std_logic;
    tl_if_a_valid   : in    std_logic;
    tl_if_a_ready   : out   std_logic;

    -- TileLink D-channel response signals for the configuration path.
    tl_if_d_opcode  : out   std_logic_vector(2 downto 0);
    tl_if_d_param   : out   std_logic_vector(2 downto 0);
    tl_if_d_size    : out   std_logic_vector(TL_SZW - 1 downto 0);
    tl_if_d_source  : out   std_logic_vector(TL_SRCW - 1 downto 0);
    tl_if_d_sink    : out   std_logic;
    tl_if_d_denied  : out   std_logic;
    tl_if_d_data    : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    tl_if_d_corrupt : out   std_logic;
    tl_if_d_valid   : out   std_logic;
    tl_if_d_ready   : in    std_logic;

    -- TileLink UL Master Interface (Local Memory)
    tl_a_opcode  : out   std_logic_vector(2 downto 0);
    tl_a_param   : out   std_logic_vector(2 downto 0);
    tl_a_size    : out   std_logic_vector(TL_SZW - 1 downto 0);
    tl_a_source  : out   std_logic_vector(TL_SRCW - 1 downto 0);
    tl_a_address : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
    tl_a_mask    : out   std_logic_vector(TL_DBW - 1 downto 0);
    tl_a_data    : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    tl_a_corrupt : out   std_logic;
    tl_a_valid   : out   std_logic;
    tl_a_ready   : in    std_logic;

    -- TileLink D-channel response signals for the local bus path.
    tl_d_opcode  : in    std_logic_vector(2 downto 0);
    tl_d_param   : in    std_logic_vector(2 downto 0);
    tl_d_size    : in    std_logic_vector(TL_SZW - 1 downto 0);
    tl_d_source  : in    std_logic_vector(TL_SRCW - 1 downto 0);
    tl_d_sink    : in    std_logic;
    tl_d_denied  : in    std_logic;
    tl_d_data    : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    tl_d_corrupt : in    std_logic;
    tl_d_valid   : in    std_logic;
    tl_d_ready   : out   std_logic;

    -- Interrupt indications for completed requests.
    irq : out   std_logic_vector(TABLE_ENTRIES - 1 downto 0)
  );
end peripheral_dma_top_tl;

-- Arbitrate local bus access among the request, response and target paths.

architecture rtl of peripheral_dma_top_tl is

  component peripheral_dma_interface_tl
    generic (
      -- Data path widths and transfer configuration.
      ADDR_WIDTH : integer := 32;
      DATA_WIDTH : integer := 32;

      -- Request table capacity and index sizing.
      TABLE_ENTRIES          : integer := 4;
      TABLE_ENTRIES_PTRWIDTH : integer := 2;

      -- Local tile identity for packet routing.
      TILEID : integer := 0
    );
    port (
      -- Clock and reset for this interface.
      clk : in    std_logic;
      rst : in    std_logic;

      -- TileLink A-channel request signals for the configuration path.
      tl_if_a_opcode  : in    std_logic_vector(2 downto 0);
      tl_if_a_param   : in    std_logic_vector(2 downto 0);
      tl_if_a_size    : in    std_logic_vector(TL_SZW - 1 downto 0);
      tl_if_a_source  : in    std_logic_vector(TL_SRCW - 1 downto 0);
      tl_if_a_address : in    std_logic_vector(ADDR_WIDTH - 1 downto 0);
      tl_if_a_mask    : in    std_logic_vector(TL_DBW - 1 downto 0);
      tl_if_a_data    : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
      tl_if_a_corrupt : in    std_logic;
      tl_if_a_valid   : in    std_logic;
      tl_if_a_ready   : out   std_logic;

      -- TileLink D-channel response signals for the configuration path.
      tl_if_d_opcode  : out   std_logic_vector(2 downto 0);
      tl_if_d_param   : out   std_logic_vector(2 downto 0);
      tl_if_d_size    : out   std_logic_vector(TL_SZW - 1 downto 0);
      tl_if_d_source  : out   std_logic_vector(TL_SRCW - 1 downto 0);
      tl_if_d_sink    : out   std_logic;
      tl_if_d_denied  : out   std_logic;
      tl_if_d_data    : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
      tl_if_d_corrupt : out   std_logic;
      tl_if_d_valid   : out   std_logic;
      tl_if_d_ready   : in    std_logic;

      -- Descriptor data, field enables and entry selection.
      if_write_req    : out   std_logic_vector(DMA_REQUEST_WIDTH - 1 downto 0);
      if_write_pos    : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      if_write_select : out   std_logic_vector(DMA_REQMASK_WIDTH - 1 downto 0);
      if_write_en     : out   std_logic;

      -- Address and controls for request activation and status.
      if_valid_pos  : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      if_valid_set  : out   std_logic;
      if_valid_en   : out   std_logic;
      if_validrd_en : out   std_logic;

      -- Completion state of the request table entries.
      done : in    std_logic_vector(TABLE_ENTRIES - 1 downto 0)
    );
  end component;

  component peripheral_dma_request_table
    generic (
      -- Request table capacity and index sizing.
      TABLE_ENTRIES          : integer := 4;
      TABLE_ENTRIES_PTRWIDTH : integer := integer(log2(real(4)));
      GENERATE_INTERRUPT     : integer := 1
    );
    port (
      -- Clock and reset for this interface.
      clk : in    std_logic;
      rst : in    std_logic;

      -- Descriptor data, field enables and entry selection.
      if_write_req    : in    std_logic_vector(DMA_REQUEST_WIDTH - 1 downto 0);
      if_write_pos    : in    std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      if_write_select : in    std_logic_vector(DMA_REQMASK_WIDTH - 1 downto 0);
      if_write_en     : in    std_logic;

      -- Address and controls for request activation and status.
      if_valid_pos  : in    std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      if_valid_set  : in    std_logic;
      if_valid_en   : in    std_logic;
      if_validrd_en : in    std_logic;

      -- Packed request and table selection.
      ctrl_read_req : out   std_logic_vector(DMA_REQUEST_WIDTH - 1 downto 0);
      ctrl_read_pos : in    std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);

      -- Completion index and write enable for the request table.
      ctrl_done_pos : in    std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      ctrl_done_en  : in    std_logic;

      -- Entries available for arbitration.
      valid : out   std_logic_vector(TABLE_ENTRIES - 1 downto 0);
      done  : out   std_logic_vector(TABLE_ENTRIES - 1 downto 0);

      -- Interrupt indications for completed requests.
      irq : out   std_logic_vector(TABLE_ENTRIES - 1 downto 0)
    );
  end component;

  component peripheral_dma_initiator_tl
    generic (
      -- Data path widths and transfer configuration.
      ADDR_WIDTH : integer := 32;
      DATA_WIDTH : integer := 32;

      -- Request table capacity and index sizing.
      TABLE_ENTRIES          : integer := 4;
      TABLE_ENTRIES_PTRWIDTH : integer := integer(log2(real(4)));
      TILEID                 : integer := 0;
      NOC_PACKET_SIZE        : integer := 16
    );
    port (
      -- Clock and reset for this interface.
      clk : in    std_logic;
      rst : in    std_logic;

      -- Index and contents of the selected descriptor.
      ctrl_read_pos : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      ctrl_read_req : in    std_logic_vector(DMA_REQUEST_WIDTH - 1 downto 0);

      -- Entries available for arbitration.
      valid : in    std_logic_vector(TABLE_ENTRIES - 1 downto 0);

      -- Completion index and write enable for the request table.
      ctrl_done_pos : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      ctrl_done_en  : out   std_logic;

      -- Outgoing flits and flow control.
      noc_out_flit  : out   std_logic_vector(FLIT_WIDTH - 1 downto 0);
      noc_out_valid : out   std_logic;
      noc_out_ready : in    std_logic;

      -- Incoming flits and flow control.
      noc_in_flit  : in    std_logic_vector(FLIT_WIDTH - 1 downto 0);
      noc_in_valid : in    std_logic;
      noc_in_ready : out   std_logic;

      -- TileLink A-channel request signals for the initiator read path.
      tl_req_a_opcode  : out   std_logic_vector(2 downto 0);
      tl_req_a_param   : out   std_logic_vector(2 downto 0);
      tl_req_a_size    : out   std_logic_vector(TL_SZW - 1 downto 0);
      tl_req_a_source  : out   std_logic_vector(TL_SRCW - 1 downto 0);
      tl_req_a_address : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
      tl_req_a_mask    : out   std_logic_vector(TL_DBW - 1 downto 0);
      tl_req_a_data    : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
      tl_req_a_corrupt : out   std_logic;
      tl_req_a_valid   : out   std_logic;
      tl_req_a_ready   : in    std_logic;

      -- TileLink D-channel response signals for the initiator read path.
      tl_req_d_opcode  : in    std_logic_vector(2 downto 0);
      tl_req_d_param   : in    std_logic_vector(2 downto 0);
      tl_req_d_size    : in    std_logic_vector(TL_SZW - 1 downto 0);
      tl_req_d_source  : in    std_logic_vector(TL_SRCW - 1 downto 0);
      tl_req_d_sink    : in    std_logic;
      tl_req_d_denied  : in    std_logic;
      tl_req_d_data    : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
      tl_req_d_corrupt : in    std_logic;
      tl_req_d_valid   : in    std_logic;
      tl_req_d_ready   : out   std_logic;

      -- TileLink A-channel request signals for the response write path.
      tl_res_a_opcode  : out   std_logic_vector(2 downto 0);
      tl_res_a_param   : out   std_logic_vector(2 downto 0);
      tl_res_a_size    : out   std_logic_vector(TL_SZW - 1 downto 0);
      tl_res_a_source  : out   std_logic_vector(TL_SRCW - 1 downto 0);
      tl_res_a_address : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
      tl_res_a_mask    : out   std_logic_vector(TL_DBW - 1 downto 0);
      tl_res_a_data    : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
      tl_res_a_corrupt : out   std_logic;
      tl_res_a_valid   : out   std_logic;
      tl_res_a_ready   : in    std_logic;

      -- TileLink D-channel response signals for the response write path.
      tl_res_d_opcode  : in    std_logic_vector(2 downto 0);
      tl_res_d_param   : in    std_logic_vector(2 downto 0);
      tl_res_d_size    : in    std_logic_vector(TL_SZW - 1 downto 0);
      tl_res_d_source  : in    std_logic_vector(TL_SRCW - 1 downto 0);
      tl_res_d_sink    : in    std_logic;
      tl_res_d_denied  : in    std_logic;
      tl_res_d_data    : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
      tl_res_d_corrupt : in    std_logic;
      tl_res_d_valid   : in    std_logic;
      tl_res_d_ready   : out   std_logic
    );
  end component;

  component peripheral_dma_target_tl
    generic (
      -- Data path widths and transfer configuration.
      ADDR_WIDTH : integer := 32;
      DATA_WIDTH : integer := 32;

      -- Data path widths and transfer configuration.
      FLIT_WIDTH         : integer                      := 34;
      STATE_WIDTH        : integer                      := 4;
      STATE_IDLE         : std_logic_vector(3 downto 0) := "0000";
      STATE_L2R_GETADDR  : std_logic_vector(3 downto 0) := "0001";
      STATE_L2R_A        : std_logic_vector(3 downto 0) := "0010";
      STATE_L2R_D        : std_logic_vector(3 downto 0) := "0011";
      STATE_L2R_SENDRESP : std_logic_vector(3 downto 0) := "0100";
      STATE_R2L_GETLADDR : std_logic_vector(3 downto 0) := "0101";
      STATE_R2L_GETRADDR : std_logic_vector(3 downto 0) := "0110";
      STATE_R2L_GENHDR   : std_logic_vector(3 downto 0) := "0111";
      STATE_R2L_GENADDR  : std_logic_vector(3 downto 0) := "1000";
      STATE_R2L_DATA     : std_logic_vector(3 downto 0) := "1001";

      -- Request table capacity and index sizing.
      TABLE_ENTRIES          : integer := 4;
      TABLE_ENTRIES_PTRWIDTH : integer := integer(log2(real(4)));
      TILEID                 : integer := 0;
      NOC_PACKET_SIZE        : integer := 16
    );
    port (
      -- Clock and reset for this interface.
      clk : in    std_logic;
      rst : in    std_logic;

      -- Outgoing flits and flow control.
      noc_out_flit  : out   std_logic_vector(FLIT_WIDTH - 1 downto 0);
      noc_out_valid : out   std_logic;
      noc_out_ready : in    std_logic;

      -- Incoming flits and flow control.
      noc_in_flit  : in    std_logic_vector(FLIT_WIDTH - 1 downto 0);
      noc_in_valid : in    std_logic;
      noc_in_ready : out   std_logic;

      -- TileLink A-channel request signals for the local bus path.
      tl_a_opcode  : out   std_logic_vector(2 downto 0);
      tl_a_param   : out   std_logic_vector(2 downto 0);
      tl_a_size    : out   std_logic_vector(TL_SZW - 1 downto 0);
      tl_a_source  : out   std_logic_vector(TL_SRCW - 1 downto 0);
      tl_a_address : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
      tl_a_mask    : out   std_logic_vector(TL_DBW - 1 downto 0);
      tl_a_data    : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
      tl_a_corrupt : out   std_logic;
      tl_a_valid   : out   std_logic;
      tl_a_ready   : in    std_logic;

      -- TileLink D-channel response signals for the local bus path.
      tl_d_opcode  : in    std_logic_vector(2 downto 0);
      tl_d_param   : in    std_logic_vector(2 downto 0);
      tl_d_size    : in    std_logic_vector(TL_SZW - 1 downto 0);
      tl_d_source  : in    std_logic_vector(TL_SRCW - 1 downto 0);
      tl_d_sink    : in    std_logic;
      tl_d_denied  : in    std_logic;
      tl_d_data    : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
      tl_d_corrupt : in    std_logic;
      tl_d_valid   : in    std_logic;
      tl_d_ready   : out   std_logic
    );
  end component;

  -- Bus owner encodings for requester, responder and target.
  constant TL_ARB_REQ    : std_logic_vector(1 downto 0) := "00";
  constant TL_ARB_RES    : std_logic_vector(1 downto 0) := "01";
  constant TL_ARB_TARGET : std_logic_vector(1 downto 0) := "10";

  -- TileLink A-channel request signals for the initiator read path.
  signal tl_req_a_opcode  : std_logic_vector(2 downto 0);
  signal tl_req_a_param   : std_logic_vector(2 downto 0);
  signal tl_req_a_size    : std_logic_vector(TL_SZW - 1 downto 0);
  signal tl_req_a_source  : std_logic_vector(TL_SRCW - 1 downto 0);
  signal tl_req_a_address : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal tl_req_a_mask    : std_logic_vector(TL_DBW - 1 downto 0);
  signal tl_req_a_data    : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal tl_req_a_corrupt : std_logic;
  signal tl_req_a_valid   : std_logic;
  signal tl_req_a_ready   : std_logic;

  -- TileLink D-channel response signals for the initiator read path.
  signal tl_req_d_opcode  : std_logic_vector(2 downto 0);
  signal tl_req_d_param   : std_logic_vector(2 downto 0);
  signal tl_req_d_size    : std_logic_vector(TL_SZW - 1 downto 0);
  signal tl_req_d_source  : std_logic_vector(TL_SRCW - 1 downto 0);
  signal tl_req_d_sink    : std_logic;
  signal tl_req_d_denied  : std_logic;
  signal tl_req_d_data    : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal tl_req_d_corrupt : std_logic;
  signal tl_req_d_valid   : std_logic;
  signal tl_req_d_ready   : std_logic;

  -- TileLink A-channel request signals for the response write path.
  signal tl_res_a_opcode  : std_logic_vector(2 downto 0);
  signal tl_res_a_param   : std_logic_vector(2 downto 0);
  signal tl_res_a_size    : std_logic_vector(TL_SZW - 1 downto 0);
  signal tl_res_a_source  : std_logic_vector(TL_SRCW - 1 downto 0);
  signal tl_res_a_address : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal tl_res_a_mask    : std_logic_vector(TL_DBW - 1 downto 0);
  signal tl_res_a_data    : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal tl_res_a_corrupt : std_logic;
  signal tl_res_a_valid   : std_logic;
  signal tl_res_a_ready   : std_logic;

  -- TileLink D-channel response signals for the response write path.
  signal tl_res_d_opcode  : std_logic_vector(2 downto 0);
  signal tl_res_d_param   : std_logic_vector(2 downto 0);
  signal tl_res_d_size    : std_logic_vector(TL_SZW - 1 downto 0);
  signal tl_res_d_source  : std_logic_vector(TL_SRCW - 1 downto 0);
  signal tl_res_d_sink    : std_logic;
  signal tl_res_d_denied  : std_logic;
  signal tl_res_d_data    : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal tl_res_d_corrupt : std_logic;
  signal tl_res_d_valid   : std_logic;
  signal tl_res_d_ready   : std_logic;

  -- TileLink A-channel request signals for the target path.
  signal tl_target_a_opcode  : std_logic_vector(2 downto 0);
  signal tl_target_a_param   : std_logic_vector(2 downto 0);
  signal tl_target_a_size    : std_logic_vector(TL_SZW - 1 downto 0);
  signal tl_target_a_source  : std_logic_vector(TL_SRCW - 1 downto 0);
  signal tl_target_a_address : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal tl_target_a_mask    : std_logic_vector(TL_DBW - 1 downto 0);
  signal tl_target_a_data    : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal tl_target_a_corrupt : std_logic;
  signal tl_target_a_valid   : std_logic;
  signal tl_target_a_ready   : std_logic;

  -- TileLink D-channel response signals for the target path.
  signal tl_target_d_opcode  : std_logic_vector(2 downto 0);
  signal tl_target_d_param   : std_logic_vector(2 downto 0);
  signal tl_target_d_size    : std_logic_vector(TL_SZW - 1 downto 0);
  signal tl_target_d_source  : std_logic_vector(TL_SRCW - 1 downto 0);
  signal tl_target_d_sink    : std_logic;
  signal tl_target_d_denied  : std_logic;
  signal tl_target_d_data    : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal tl_target_d_corrupt : std_logic;
  signal tl_target_d_valid   : std_logic;
  signal tl_target_d_ready   : std_logic;

  -- Request table read and completion feedback.
  signal ctrl_done_en    : std_logic;
  signal ctrl_done_pos   : std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
  signal ctrl_read_pos   : std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
  signal ctrl_read_req   : std_logic_vector(DMA_REQUEST_WIDTH - 1 downto 0);
  signal done            : std_logic_vector(TABLE_ENTRIES - 1 downto 0);
  signal if_valid_en     : std_logic;
  signal if_valid_pos    : std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
  signal if_valid_set    : std_logic;
  signal if_validrd_en   : std_logic;
  signal if_write_en     : std_logic;
  signal if_write_pos    : std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
  signal if_write_req    : std_logic_vector(DMA_REQUEST_WIDTH - 1 downto 0);
  signal if_write_select : std_logic_vector(DMA_REQMASK_WIDTH - 1 downto 0);
  signal valid           : std_logic_vector(TABLE_ENTRIES - 1 downto 0);

  -- Index of the descriptor selected for the outgoing request.
  signal ctrl_out_read_pos : std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
  signal ctrl_in_read_pos  : std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
  signal ctrl_write_pos    : std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);

  -- Current and next local bus owner.
  signal tl_arb     : std_logic_vector(1 downto 0);
  signal nxt_tl_arb : std_logic_vector(1 downto 0);

  -- Bus activity for arbitration among the local paths.
  signal tl_req_active    : std_logic;
  signal tl_res_active    : std_logic;
  signal tl_target_active : std_logic;
  signal tl_arb_active    : std_logic;

begin

  ctrl_out_read_pos <= (others => '0');
  ctrl_in_read_pos  <= (others => '0');
  ctrl_write_pos    <= (others => '0');

  -- Decode TileLink accesses to the DMA registers.
  u_dma_interface_tl : peripheral_dma_interface_tl
    generic map (
      ADDR_WIDTH             => ADDR_WIDTH,
      DATA_WIDTH             => DATA_WIDTH,
      TABLE_ENTRIES          => TABLE_ENTRIES,
      TABLE_ENTRIES_PTRWIDTH => TABLE_ENTRIES_PTRWIDTH,
      TILEID                 => TILEID
    )
    port map (
      clk => clk,
      rst => rst,

      tl_if_a_opcode  => tl_if_a_opcode(2 downto 0),
      tl_if_a_param   => tl_if_a_param(2 downto 0),
      tl_if_a_size    => tl_if_a_size(TL_SZW - 1 downto 0),
      tl_if_a_source  => tl_if_a_source(TL_SRCW - 1 downto 0),
      tl_if_a_address => tl_if_a_address(ADDR_WIDTH - 1 downto 0),
      tl_if_a_mask    => tl_if_a_mask(TL_DBW - 1 downto 0),
      tl_if_a_data    => tl_if_a_data(DATA_WIDTH - 1 downto 0),
      tl_if_a_corrupt => tl_if_a_corrupt,
      tl_if_a_valid   => tl_if_a_valid,
      tl_if_a_ready   => tl_if_a_ready,

      tl_if_d_opcode  => tl_if_d_opcode(2 downto 0),
      tl_if_d_param   => tl_if_d_param(2 downto 0),
      tl_if_d_size    => tl_if_d_size(TL_SZW - 1 downto 0),
      tl_if_d_source  => tl_if_d_source(TL_SRCW - 1 downto 0),
      tl_if_d_sink    => tl_if_d_sink,
      tl_if_d_denied  => tl_if_d_denied,
      tl_if_d_data    => tl_if_d_data(DATA_WIDTH - 1 downto 0),
      tl_if_d_corrupt => tl_if_d_corrupt,
      tl_if_d_valid   => tl_if_d_valid,
      tl_if_d_ready   => tl_if_d_ready,

      if_write_req    => if_write_req(DMA_REQUEST_WIDTH - 1 downto 0),
      if_write_pos    => if_write_pos(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),
      if_write_select => if_write_select(DMA_REQMASK_WIDTH - 1 downto 0),
      if_write_en     => if_write_en,

      if_valid_pos  => if_valid_pos(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),
      if_valid_set  => if_valid_set,
      if_valid_en   => if_valid_en,
      if_validrd_en => if_validrd_en,

      done => done(TABLE_ENTRIES - 1 downto 0)
    );

  -- Store descriptors and track active and completed entries.
  u_dma_request_table : peripheral_dma_request_table
    generic map (
      TABLE_ENTRIES          => TABLE_ENTRIES,
      TABLE_ENTRIES_PTRWIDTH => TABLE_ENTRIES_PTRWIDTH,
      GENERATE_INTERRUPT     => GENERATE_INTERRUPT
    )
    port map (
      clk => clk,
      rst => rst,

      if_write_req    => if_write_req(DMA_REQUEST_WIDTH - 1 downto 0),
      if_write_pos    => if_write_pos(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),
      if_write_select => if_write_select(DMA_REQMASK_WIDTH - 1 downto 0),
      if_write_en     => if_write_en,

      if_valid_pos  => if_valid_pos(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),
      if_valid_set  => if_valid_set,
      if_valid_en   => if_valid_en,
      if_validrd_en => if_validrd_en,

      ctrl_read_req => ctrl_read_req(DMA_REQUEST_WIDTH - 1 downto 0),
      ctrl_read_pos => ctrl_read_pos(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),

      ctrl_done_pos => ctrl_done_pos(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),
      ctrl_done_en  => ctrl_done_en,

      valid => valid(TABLE_ENTRIES - 1 downto 0),
      done  => done(TABLE_ENTRIES - 1 downto 0),

      irq => irq(TABLE_ENTRIES - 1 downto 0)
    );

  -- Connect the request and response paths to the transfer table.
  u_dma_initiator_tl : peripheral_dma_initiator_tl
    generic map (
      ADDR_WIDTH             => ADDR_WIDTH,
      DATA_WIDTH             => DATA_WIDTH,
      TABLE_ENTRIES          => TABLE_ENTRIES,
      TABLE_ENTRIES_PTRWIDTH => TABLE_ENTRIES_PTRWIDTH,
      TILEID                 => TILEID,
      NOC_PACKET_SIZE        => NOC_PACKET_SIZE
    )
    port map (
      clk => clk,
      rst => rst,

      ctrl_read_pos => ctrl_read_pos(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),
      ctrl_read_req => ctrl_read_req(DMA_REQUEST_WIDTH - 1 downto 0),

      ctrl_done_pos => ctrl_done_pos(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),
      ctrl_done_en  => ctrl_done_en,

      valid => valid(TABLE_ENTRIES - 1 downto 0),

      noc_out_flit  => noc_out_req_flit(FLIT_WIDTH - 1 downto 0),
      noc_out_valid => noc_out_req_valid,
      noc_out_ready => noc_out_req_ready,

      noc_in_flit  => noc_in_res_flit(FLIT_WIDTH - 1 downto 0),
      noc_in_valid => noc_in_res_valid,
      noc_in_ready => noc_in_res_ready,

      tl_req_a_opcode  => tl_req_a_opcode(2 downto 0),
      tl_req_a_param   => tl_req_a_param(2 downto 0),
      tl_req_a_size    => tl_req_a_size(TL_SZW - 1 downto 0),
      tl_req_a_source  => tl_req_a_source(TL_SRCW - 1 downto 0),
      tl_req_a_address => tl_req_a_address(ADDR_WIDTH - 1 downto 0),
      tl_req_a_mask    => tl_req_a_mask(TL_DBW - 1 downto 0),
      tl_req_a_data    => tl_req_a_data(DATA_WIDTH - 1 downto 0),
      tl_req_a_corrupt => tl_req_a_corrupt,
      tl_req_a_valid   => tl_req_a_valid,
      tl_req_a_ready   => tl_req_a_ready,

      tl_req_d_opcode  => tl_req_d_opcode(2 downto 0),
      tl_req_d_param   => tl_req_d_param(2 downto 0),
      tl_req_d_size    => tl_req_d_size(TL_SZW - 1 downto 0),
      tl_req_d_source  => tl_req_d_source(TL_SRCW - 1 downto 0),
      tl_req_d_sink    => tl_req_d_sink,
      tl_req_d_denied  => tl_req_d_denied,
      tl_req_d_data    => tl_req_d_data(DATA_WIDTH - 1 downto 0),
      tl_req_d_corrupt => tl_req_d_corrupt,
      tl_req_d_valid   => tl_req_d_valid,
      tl_req_d_ready   => tl_req_d_ready,

      tl_res_a_opcode  => tl_res_a_opcode(2 downto 0),
      tl_res_a_param   => tl_res_a_param(2 downto 0),
      tl_res_a_size    => tl_res_a_size(TL_SZW - 1 downto 0),
      tl_res_a_source  => tl_res_a_source(TL_SRCW - 1 downto 0),
      tl_res_a_address => tl_res_a_address(ADDR_WIDTH - 1 downto 0),
      tl_res_a_mask    => tl_res_a_mask(TL_DBW - 1 downto 0),
      tl_res_a_data    => tl_res_a_data(DATA_WIDTH - 1 downto 0),
      tl_res_a_corrupt => tl_res_a_corrupt,
      tl_res_a_valid   => tl_res_a_valid,
      tl_res_a_ready   => tl_res_a_ready,

      tl_res_d_opcode  => tl_res_d_opcode(2 downto 0),
      tl_res_d_param   => tl_res_d_param(2 downto 0),
      tl_res_d_size    => tl_res_d_size(TL_SZW - 1 downto 0),
      tl_res_d_source  => tl_res_d_source(TL_SRCW - 1 downto 0),
      tl_res_d_sink    => tl_res_d_sink,
      tl_res_d_denied  => tl_res_d_denied,
      tl_res_d_data    => tl_res_d_data(DATA_WIDTH - 1 downto 0),
      tl_res_d_corrupt => tl_res_d_corrupt,
      tl_res_d_valid   => tl_res_d_valid,
      tl_res_d_ready   => tl_res_d_ready
    );

  -- Service network requests through the local TileLink interface.
  u_dma_target_tl : peripheral_dma_target_tl
    generic map (
      ADDR_WIDTH             => ADDR_WIDTH,
      DATA_WIDTH             => DATA_WIDTH,
      TABLE_ENTRIES          => TABLE_ENTRIES,
      TABLE_ENTRIES_PTRWIDTH => TABLE_ENTRIES_PTRWIDTH,
      TILEID                 => TILEID,
      NOC_PACKET_SIZE        => NOC_PACKET_SIZE
    )
    port map (
      clk => clk,
      rst => rst,

      noc_out_flit  => noc_out_res_flit(FLIT_WIDTH - 1 downto 0),
      noc_out_valid => noc_out_res_valid,
      noc_out_ready => noc_out_res_ready,

      noc_in_flit  => noc_in_req_flit(FLIT_WIDTH - 1 downto 0),
      noc_in_valid => noc_in_req_valid,
      noc_in_ready => noc_in_req_ready,

      tl_a_opcode  => tl_target_a_opcode(2 downto 0),
      tl_a_param   => tl_target_a_param(2 downto 0),
      tl_a_size    => tl_target_a_size(TL_SZW - 1 downto 0),
      tl_a_source  => tl_target_a_source(TL_SRCW - 1 downto 0),
      tl_a_address => tl_target_a_address(ADDR_WIDTH - 1 downto 0),
      tl_a_mask    => tl_target_a_mask(TL_DBW - 1 downto 0),
      tl_a_data    => tl_target_a_data(DATA_WIDTH - 1 downto 0),
      tl_a_corrupt => tl_target_a_corrupt,
      tl_a_valid   => tl_target_a_valid,
      tl_a_ready   => tl_target_a_ready,

      tl_d_opcode  => tl_target_d_opcode(2 downto 0),
      tl_d_param   => tl_target_d_param(2 downto 0),
      tl_d_size    => tl_target_d_size(TL_SZW - 1 downto 0),
      tl_d_source  => tl_target_d_source(TL_SRCW - 1 downto 0),
      tl_d_sink    => tl_target_d_sink,
      tl_d_denied  => tl_target_d_denied,
      tl_d_data    => tl_target_d_data(DATA_WIDTH - 1 downto 0),
      tl_d_corrupt => tl_target_d_corrupt,
      tl_d_valid   => tl_target_d_valid,
      tl_d_ready   => tl_target_d_ready
    );

  -- Capture the selected bus owner on the rising clock edge.
  p_register_owner : process (clk)
  begin

    if (rising_edge(clk)) then
      if (rst = '1') then
        tl_arb <= TL_ARB_TARGET;
      else
        tl_arb <= nxt_tl_arb;
      end if;
    end if;

  end process p_register_owner;

  tl_req_active    <= tl_req_a_valid or tl_req_d_ready;
  tl_res_active    <= tl_res_a_valid or tl_res_d_ready;
  tl_target_active <= tl_target_a_valid or tl_target_d_ready;

  tl_arb_active <= (to_stdlogic(tl_arb = TL_ARB_REQ) and tl_req_active) or
                   (to_stdlogic(tl_arb = TL_ARB_RES) and tl_res_active) or
                   (to_stdlogic(tl_arb = TL_ARB_TARGET) and tl_target_active);

  -- Keep the current owner while its bus transaction is active.
  p_select_owner : process (tl_arb_active, tl_arb, tl_target_active, tl_res_active, tl_req_active)
  begin

    if (tl_arb_active = '1') then
      nxt_tl_arb <= tl_arb;
    else
      if (tl_target_active = '1') then
        nxt_tl_arb <= TL_ARB_TARGET;
      elsif (tl_res_active = '1') then
        nxt_tl_arb <= TL_ARB_RES;
      elsif (tl_req_active = '1') then
        nxt_tl_arb <= TL_ARB_REQ;
      else
        nxt_tl_arb <= TL_ARB_TARGET;
      end if;
    end if;

  end process p_select_owner;

  -- Route the selected request to the bus and return its response.
  p_route_bus : process (tl_arb, tl_a_ready, tl_d_opcode, tl_d_param, tl_d_size, tl_d_source,
                          tl_d_sink, tl_d_denied, tl_d_data, tl_d_corrupt, tl_d_valid,
                          tl_target_a_opcode, tl_target_a_param, tl_target_a_size, tl_target_a_source,
                          tl_target_a_address, tl_target_a_mask, tl_target_a_data, tl_target_a_corrupt,
                          tl_target_a_valid, tl_target_d_ready,
                          tl_res_a_opcode, tl_res_a_param, tl_res_a_size, tl_res_a_source,
                          tl_res_a_address, tl_res_a_mask, tl_res_a_data, tl_res_a_corrupt,
                          tl_res_a_valid, tl_res_d_ready,
                          tl_req_a_opcode, tl_req_a_param, tl_req_a_size, tl_req_a_source,
                          tl_req_a_address, tl_req_a_mask, tl_req_a_data, tl_req_a_corrupt,
                          tl_req_a_valid, tl_req_d_ready)
  begin

    tl_a_opcode  <= TL_A_GET;
    tl_a_param   <= "000";
    tl_a_size    <= TL_SIZE_WORD;
    tl_a_source  <= (others => '0');
    tl_a_address <= (others => '0');
    tl_a_mask    <= "0000";
    tl_a_data    <= (others => '0');
    tl_a_corrupt <= '0';
    tl_a_valid   <= '0';
    tl_d_ready   <= '0';

    tl_req_a_ready   <= '0';
    tl_req_d_opcode  <= TL_D_ACCESS_ACK;
    tl_req_d_param   <= "000";
    tl_req_d_size    <= TL_SIZE_WORD;
    tl_req_d_source  <= (others => '0');
    tl_req_d_sink    <= '0';
    tl_req_d_denied  <= '0';
    tl_req_d_data    <= (others => '0');
    tl_req_d_corrupt <= '0';
    tl_req_d_valid   <= '0';

    tl_res_a_ready   <= '0';
    tl_res_d_opcode  <= TL_D_ACCESS_ACK;
    tl_res_d_param   <= "000";
    tl_res_d_size    <= TL_SIZE_WORD;
    tl_res_d_source  <= (others => '0');
    tl_res_d_sink    <= '0';
    tl_res_d_denied  <= '0';
    tl_res_d_data    <= (others => '0');
    tl_res_d_corrupt <= '0';
    tl_res_d_valid   <= '0';

    tl_target_a_ready   <= '0';
    tl_target_d_opcode  <= TL_D_ACCESS_ACK;
    tl_target_d_param   <= "000";
    tl_target_d_size    <= TL_SIZE_WORD;
    tl_target_d_source  <= (others => '0');
    tl_target_d_sink    <= '0';
    tl_target_d_denied  <= '0';
    tl_target_d_data    <= (others => '0');
    tl_target_d_corrupt <= '0';
    tl_target_d_valid   <= '0';

    if (tl_arb = TL_ARB_TARGET) then
      tl_a_opcode         <= tl_target_a_opcode;
      tl_a_param          <= tl_target_a_param;
      tl_a_size           <= tl_target_a_size;
      tl_a_source         <= tl_target_a_source;
      tl_a_address        <= tl_target_a_address;
      tl_a_mask           <= tl_target_a_mask;
      tl_a_data           <= tl_target_a_data;
      tl_a_corrupt        <= tl_target_a_corrupt;
      tl_a_valid          <= tl_target_a_valid;
      tl_d_ready          <= tl_target_d_ready;
      tl_target_a_ready   <= tl_a_ready;
      tl_target_d_opcode  <= tl_d_opcode;
      tl_target_d_param   <= tl_d_param;
      tl_target_d_size    <= tl_d_size;
      tl_target_d_source  <= tl_d_source;
      tl_target_d_sink    <= tl_d_sink;
      tl_target_d_denied  <= tl_d_denied;
      tl_target_d_data    <= tl_d_data;
      tl_target_d_corrupt <= tl_d_corrupt;
      tl_target_d_valid   <= tl_d_valid;
    elsif (tl_arb = TL_ARB_RES) then
      tl_a_opcode      <= tl_res_a_opcode;
      tl_a_param       <= tl_res_a_param;
      tl_a_size        <= tl_res_a_size;
      tl_a_source      <= tl_res_a_source;
      tl_a_address     <= tl_res_a_address;
      tl_a_mask        <= tl_res_a_mask;
      tl_a_data        <= tl_res_a_data;
      tl_a_corrupt     <= tl_res_a_corrupt;
      tl_a_valid       <= tl_res_a_valid;
      tl_d_ready       <= tl_res_d_ready;
      tl_res_a_ready   <= tl_a_ready;
      tl_res_d_opcode  <= tl_d_opcode;
      tl_res_d_param   <= tl_d_param;
      tl_res_d_size    <= tl_d_size;
      tl_res_d_source  <= tl_d_source;
      tl_res_d_sink    <= tl_d_sink;
      tl_res_d_denied  <= tl_d_denied;
      tl_res_d_data    <= tl_d_data;
      tl_res_d_corrupt <= tl_d_corrupt;
      tl_res_d_valid   <= tl_d_valid;
    elsif (tl_arb = TL_ARB_REQ) then
      tl_a_opcode      <= tl_req_a_opcode;
      tl_a_param       <= tl_req_a_param;
      tl_a_size        <= tl_req_a_size;
      tl_a_source      <= tl_req_a_source;
      tl_a_address     <= tl_req_a_address;
      tl_a_mask        <= tl_req_a_mask;
      tl_a_data        <= tl_req_a_data;
      tl_a_corrupt     <= tl_req_a_corrupt;
      tl_a_valid       <= tl_req_a_valid;
      tl_d_ready       <= tl_req_d_ready;
      tl_req_a_ready   <= tl_a_ready;
      tl_req_d_opcode  <= tl_d_opcode;
      tl_req_d_param   <= tl_d_param;
      tl_req_d_size    <= tl_d_size;
      tl_req_d_source  <= tl_d_source;
      tl_req_d_sink    <= tl_d_sink;
      tl_req_d_denied  <= tl_d_denied;
      tl_req_d_data    <= tl_d_data;
      tl_req_d_corrupt <= tl_d_corrupt;
      tl_req_d_valid   <= tl_d_valid;
    end if;

  end process p_route_bus;

end rtl;

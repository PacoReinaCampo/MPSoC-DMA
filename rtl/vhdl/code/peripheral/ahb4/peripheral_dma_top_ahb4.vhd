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
--              AMBA4 AHB-Lite Bus Interface                                  --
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
  use work.peripheral_ahb4_pkg.all;

-- Connect the DMA request table, network and AHB4 interfaces.

entity peripheral_dma_top_ahb4 is
  generic (
    -- Data path widths and transfer configuration.
    ADDR_WIDTH             : integer := 32;
    DATA_WIDTH             : integer := 32;
    TABLE_ENTRIES          : integer := 4;
    TABLE_ENTRIES_PTRWIDTH : integer := integer(ceil(log2(real(4))));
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

    -- AHB4 request signals for the configuration path.
    ahb4_if_hsel      : in    std_logic;
    ahb4_if_haddr     : in    std_logic_vector(ADDR_WIDTH - 1 downto 0);
    ahb4_if_hwdata    : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    ahb4_if_hwrite    : in    std_logic;
    ahb4_if_hsize     : in    std_logic_vector(2 downto 0);
    ahb4_if_hburst    : in    std_logic_vector(2 downto 0);
    ahb4_if_hprot     : in    std_logic_vector(3 downto 0);
    ahb4_if_htrans    : in    std_logic_vector(1 downto 0);
    ahb4_if_hmastlock : in    std_logic;

    -- AHB4 read data signals for the configuration path.
    ahb4_if_hrdata : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    ahb4_if_hready : out   std_logic;
    ahb4_if_hresp  : out   std_logic;

    -- AHB4 request signals for the local bus path.
    ahb4_hsel      : out   std_logic;
    ahb4_haddr     : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
    ahb4_hwdata    : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    ahb4_hwrite    : out   std_logic;
    ahb4_hsize     : out   std_logic_vector(2 downto 0);
    ahb4_hburst    : out   std_logic_vector(2 downto 0);
    ahb4_hprot     : out   std_logic_vector(3 downto 0);
    ahb4_htrans    : out   std_logic_vector(1 downto 0);
    ahb4_hmastlock : out   std_logic;

    -- AHB4 read data signals for the local bus path.
    ahb4_hrdata : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    ahb4_hready : in    std_logic;
    ahb4_hresp  : in    std_logic;

    -- Interrupt indications for completed requests.
    irq : out   std_logic_vector(TABLE_ENTRIES - 1 downto 0)
  );
end peripheral_dma_top_ahb4;

-- Arbitrate local bus access among the request, response and target paths.

architecture rtl of peripheral_dma_top_ahb4 is

  component peripheral_dma_interface_ahb4
    generic (
      -- Data path widths and transfer configuration.
      ADDR_WIDTH             : integer := 32;
      DATA_WIDTH             : integer := 32;
      TABLE_ENTRIES          : integer := 4;
      TABLE_ENTRIES_PTRWIDTH : integer := 2;
      TILEID                 : integer := 0
    );
    port (
      -- Clock and reset for this interface.
      clk               : in    std_logic;
      rst               : in    std_logic;
      ahb4_if_hsel      : in    std_logic;
      ahb4_if_haddr     : in    std_logic_vector(ADDR_WIDTH - 1 downto 0);
      ahb4_if_hwdata    : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
      ahb4_if_hwrite    : in    std_logic;
      ahb4_if_hsize     : in    std_logic_vector(2 downto 0);
      ahb4_if_hburst    : in    std_logic_vector(2 downto 0);
      ahb4_if_hprot     : in    std_logic_vector(3 downto 0);
      ahb4_if_htrans    : in    std_logic_vector(1 downto 0);
      ahb4_if_hmastlock : in    std_logic;
      ahb4_if_hrdata    : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
      ahb4_if_hready    : out   std_logic;
      ahb4_if_hresp     : out   std_logic;
      if_write_req      : out   std_logic_vector(DMA_REQUEST_WIDTH - 1 downto 0);
      if_write_pos      : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      if_write_select   : out   std_logic_vector(DMA_REQMASK_WIDTH - 1 downto 0);
      if_write_en       : out   std_logic;
      if_valid_pos      : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      if_valid_set      : out   std_logic;
      if_valid_en       : out   std_logic;
      if_validrd_en     : out   std_logic;
      done              : in    std_logic_vector(TABLE_ENTRIES - 1 downto 0)
    );
  end component;

  component peripheral_dma_request_table
    generic (
      -- Request table capacity and index sizing.
      TABLE_ENTRIES          : integer := 4;
      TABLE_ENTRIES_PTRWIDTH : integer := integer(ceil(log2(real(4))));
      GENERATE_INTERRUPT     : integer := 1
    );
    port (
      -- Clock and reset for this interface.
      clk             : in    std_logic;
      rst             : in    std_logic;
      if_write_req    : in    std_logic_vector(DMA_REQUEST_WIDTH - 1 downto 0);
      if_write_pos    : in    std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      if_write_select : in    std_logic_vector(DMA_REQMASK_WIDTH - 1 downto 0);
      if_write_en     : in    std_logic;
      if_valid_pos    : in    std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      if_valid_set    : in    std_logic;
      if_valid_en     : in    std_logic;
      if_validrd_en   : in    std_logic;
      ctrl_read_req   : out   std_logic_vector(DMA_REQUEST_WIDTH - 1 downto 0);
      ctrl_read_pos   : in    std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      ctrl_done_pos   : in    std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      ctrl_done_en    : in    std_logic;
      valid           : out   std_logic_vector(TABLE_ENTRIES - 1 downto 0);
      done            : out   std_logic_vector(TABLE_ENTRIES - 1 downto 0);
      irq             : out   std_logic_vector(TABLE_ENTRIES - 1 downto 0)
    );
  end component;

  component peripheral_dma_initiator_ahb4
    generic (
      -- Data path widths and transfer configuration.
      ADDR_WIDTH             : integer := 32;
      DATA_WIDTH             : integer := 32;
      TABLE_ENTRIES          : integer := 4;
      TABLE_ENTRIES_PTRWIDTH : integer := integer(ceil(log2(real(4))));
      TILEID                 : integer := 0;
      NOC_PACKET_SIZE        : integer := 16
    );
    port (
      -- Clock and reset for this interface.
      clk                : in    std_logic;
      rst                : in    std_logic;
      ctrl_read_pos      : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      ctrl_read_req      : in    std_logic_vector(DMA_REQUEST_WIDTH - 1 downto 0);
      ctrl_done_pos      : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      ctrl_done_en       : out   std_logic;
      valid              : in    std_logic_vector(TABLE_ENTRIES - 1 downto 0);
      noc_out_flit       : out   std_logic_vector(FLIT_WIDTH - 1 downto 0);
      noc_out_valid      : out   std_logic;
      noc_out_ready      : in    std_logic;
      noc_in_flit        : in    std_logic_vector(FLIT_WIDTH - 1 downto 0);
      noc_in_valid       : in    std_logic;
      noc_in_ready       : out   std_logic;
      ahb4_req_hsel      : out   std_logic;
      ahb4_req_haddr     : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
      ahb4_req_hwdata    : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
      ahb4_req_hwrite    : out   std_logic;
      ahb4_req_hsize     : out   std_logic_vector(2 downto 0);
      ahb4_req_hburst    : out   std_logic_vector(2 downto 0);
      ahb4_req_hprot     : out   std_logic_vector(3 downto 0);
      ahb4_req_htrans    : out   std_logic_vector(1 downto 0);
      ahb4_req_hmastlock : out   std_logic;
      ahb4_req_hrdata    : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
      ahb4_req_hready    : in    std_logic;
      ahb4_req_hresp     : in    std_logic;
      ahb4_res_hsel      : out   std_logic;
      ahb4_res_haddr     : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
      ahb4_res_hwdata    : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
      ahb4_res_hwrite    : out   std_logic;
      ahb4_res_hsize     : out   std_logic_vector(2 downto 0);
      ahb4_res_hburst    : out   std_logic_vector(2 downto 0);
      ahb4_res_hprot     : out   std_logic_vector(3 downto 0);
      ahb4_res_htrans    : out   std_logic_vector(1 downto 0);
      ahb4_res_hmastlock : out   std_logic;
      ahb4_res_hrdata    : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
      ahb4_res_hready    : in    std_logic;
      ahb4_res_hresp     : in    std_logic
    );
  end component;

  component peripheral_dma_target_ahb4
    generic (
      -- Data path widths and transfer configuration.
      ADDR_WIDTH             : integer                      := 32;
      DATA_WIDTH             : integer                      := 32;
      FLIT_WIDTH             : integer                      := 34;
      STATE_WIDTH            : integer                      := 4;
      STATE_IDLE             : std_logic_vector(3 downto 0) := "0000";
      STATE_L2R_GETADDR      : std_logic_vector(3 downto 0) := "0001";
      STATE_L2R_ADDR         : std_logic_vector(3 downto 0) := "0010";
      STATE_L2R_DATA         : std_logic_vector(3 downto 0) := "0011";
      STATE_L2R_SENDRESP     : std_logic_vector(3 downto 0) := "0100";
      STATE_R2L_GETLADDR     : std_logic_vector(3 downto 0) := "0101";
      STATE_R2L_GETRADDR     : std_logic_vector(3 downto 0) := "0110";
      STATE_R2L_GENHDR       : std_logic_vector(3 downto 0) := "0111";
      STATE_R2L_GENADDR      : std_logic_vector(3 downto 0) := "1000";
      STATE_R2L_DATA         : std_logic_vector(3 downto 0) := "1001";
      TABLE_ENTRIES          : integer                      := 4;
      TABLE_ENTRIES_PTRWIDTH : integer                      := integer(ceil(log2(real(4))));
      TILEID                 : integer                      := 0;
      NOC_PACKET_SIZE        : integer                      := 16
    );
    port (
      -- Clock and reset for this interface.
      clk            : in    std_logic;
      rst            : in    std_logic;
      noc_out_flit   : out   std_logic_vector(FLIT_WIDTH - 1 downto 0);
      noc_out_valid  : out   std_logic;
      noc_out_ready  : in    std_logic;
      noc_in_flit    : in    std_logic_vector(FLIT_WIDTH - 1 downto 0);
      noc_in_valid   : in    std_logic;
      noc_in_ready   : out   std_logic;
      ahb4_hsel      : out   std_logic;
      ahb4_haddr     : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
      ahb4_hwdata    : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
      ahb4_hwrite    : out   std_logic;
      ahb4_hsize     : out   std_logic_vector(2 downto 0);
      ahb4_hburst    : out   std_logic_vector(2 downto 0);
      ahb4_hprot     : out   std_logic_vector(3 downto 0);
      ahb4_htrans    : out   std_logic_vector(1 downto 0);
      ahb4_hmastlock : out   std_logic;
      ahb4_hrdata    : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
      ahb4_hready    : in    std_logic;
      ahb4_hresp     : in    std_logic
    );
  end component;

  -- Bus owner encodings for requester, responder and target.
  constant AHB4_ARB_REQ    : std_logic_vector(1 downto 0) := "00";
  constant AHB4_ARB_RES    : std_logic_vector(1 downto 0) := "01";
  constant AHB4_ARB_TARGET : std_logic_vector(1 downto 0) := "10";

  -- AHB4 request signals for the initiator read path.
  signal ahb4_req_haddr     : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal ahb4_req_hwdata    : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal ahb4_req_hmastlock : std_logic;
  signal ahb4_req_hsel      : std_logic;
  signal ahb4_req_hwrite    : std_logic;
  signal ahb4_req_hsize     : std_logic_vector(2 downto 0);
  signal ahb4_req_hprot     : std_logic_vector(3 downto 0);
  signal ahb4_req_hburst    : std_logic_vector(2 downto 0);
  signal ahb4_req_htrans    : std_logic_vector(1 downto 0);
  signal ahb4_req_hrdata    : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal ahb4_req_hready    : std_logic;
  signal ahb4_req_hresp     : std_logic;

  -- AHB4 request signals for the response write path.
  signal ahb4_res_haddr     : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal ahb4_res_hwdata    : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal ahb4_res_hmastlock : std_logic;
  signal ahb4_res_hsel      : std_logic;
  signal ahb4_res_hwrite    : std_logic;
  signal ahb4_res_hsize     : std_logic_vector(2 downto 0);
  signal ahb4_res_hprot     : std_logic_vector(3 downto 0);
  signal ahb4_res_hburst    : std_logic_vector(2 downto 0);
  signal ahb4_res_htrans    : std_logic_vector(1 downto 0);
  signal ahb4_res_hrdata    : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal ahb4_res_hready    : std_logic;
  signal ahb4_res_hresp     : std_logic;

  -- AHB4 request signals for the target path.
  signal ahb4_target_haddr     : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal ahb4_target_hwdata    : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal ahb4_target_hmastlock : std_logic;
  signal ahb4_target_hsel      : std_logic;
  signal ahb4_target_hwrite    : std_logic;
  signal ahb4_target_hsize     : std_logic_vector(2 downto 0);
  signal ahb4_target_hprot     : std_logic_vector(3 downto 0);
  signal ahb4_target_hburst    : std_logic_vector(2 downto 0);
  signal ahb4_target_htrans    : std_logic_vector(1 downto 0);
  signal ahb4_target_hrdata    : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal ahb4_target_hready    : std_logic;
  signal ahb4_target_hresp     : std_logic;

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

  -- Current and next local bus owner.
  signal ahb4_arb        : std_logic_vector(1 downto 0);
  signal nxt_ahb4_arb    : std_logic_vector(1 downto 0);
  signal ahb4_arb_active : std_logic;

begin

  -- Decode AHB4 accesses to the DMA registers.
  u_ahb4_interface : peripheral_dma_interface_ahb4
    generic map (
      ADDR_WIDTH             => ADDR_WIDTH,
      DATA_WIDTH             => DATA_WIDTH,
      TABLE_ENTRIES          => TABLE_ENTRIES,
      TABLE_ENTRIES_PTRWIDTH => TABLE_ENTRIES_PTRWIDTH,
      TILEID                 => TILEID
    )
    port map (
      ahb4_if_hrdata    => ahb4_if_hrdata(DATA_WIDTH - 1 downto 0),
      ahb4_if_hready    => ahb4_if_hready,
      ahb4_if_hresp     => ahb4_if_hresp,
      if_write_req      => if_write_req(DMA_REQUEST_WIDTH - 1 downto 0),
      if_write_pos      => if_write_pos(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),
      if_write_select   => if_write_select(DMA_REQMASK_WIDTH - 1 downto 0),
      if_write_en       => if_write_en,
      if_valid_pos      => if_valid_pos(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),
      if_valid_set      => if_valid_set,
      if_valid_en       => if_valid_en,
      if_validrd_en     => if_validrd_en,
      clk               => clk,
      rst               => rst,
      ahb4_if_hsel      => ahb4_if_hsel,
      ahb4_if_haddr     => ahb4_if_haddr(ADDR_WIDTH - 1 downto 0),
      ahb4_if_hwdata    => ahb4_if_hwdata(DATA_WIDTH - 1 downto 0),
      ahb4_if_hwrite    => ahb4_if_hwrite,
      ahb4_if_hsize     => ahb4_if_hsize(2 downto 0),
      ahb4_if_hburst    => ahb4_if_hburst(2 downto 0),
      ahb4_if_hprot     => ahb4_if_hprot(3 downto 0),
      ahb4_if_htrans    => ahb4_if_htrans(1 downto 0),
      ahb4_if_hmastlock => ahb4_if_hmastlock,
      done              => done(TABLE_ENTRIES - 1 downto 0)
    );

  -- Store descriptors and track active and completed entries.
  u_request_table : peripheral_dma_request_table
    generic map (
      TABLE_ENTRIES          => TABLE_ENTRIES,
      TABLE_ENTRIES_PTRWIDTH => TABLE_ENTRIES_PTRWIDTH,
      GENERATE_INTERRUPT     => GENERATE_INTERRUPT
    )
    port map (
      ctrl_read_req   => ctrl_read_req(DMA_REQUEST_WIDTH - 1 downto 0),
      valid           => valid(TABLE_ENTRIES - 1 downto 0),
      done            => done(TABLE_ENTRIES - 1 downto 0),
      irq             => irq(TABLE_ENTRIES - 1 downto 0),
      clk             => clk,
      rst             => rst,
      if_write_req    => if_write_req(DMA_REQUEST_WIDTH - 1 downto 0),
      if_write_pos    => if_write_pos(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),
      if_write_select => if_write_select(DMA_REQMASK_WIDTH - 1 downto 0),
      if_write_en     => if_write_en,
      if_valid_pos    => if_valid_pos(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),
      if_valid_set    => if_valid_set,
      if_valid_en     => if_valid_en,
      if_validrd_en   => if_validrd_en,
      ctrl_read_pos   => ctrl_read_pos(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),
      ctrl_done_pos   => ctrl_done_pos(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),
      ctrl_done_en    => ctrl_done_en
    );

  -- Connect the request and response paths to the transfer table.
  u_ahb4_initiator : peripheral_dma_initiator_ahb4
    generic map (
      ADDR_WIDTH             => ADDR_WIDTH,
      DATA_WIDTH             => DATA_WIDTH,
      TABLE_ENTRIES          => TABLE_ENTRIES,
      TABLE_ENTRIES_PTRWIDTH => TABLE_ENTRIES_PTRWIDTH,
      TILEID                 => TILEID,
      NOC_PACKET_SIZE        => NOC_PACKET_SIZE
    )
    port map (
      ctrl_read_pos      => ctrl_read_pos(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),
      ctrl_done_pos      => ctrl_done_pos(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),
      ctrl_done_en       => ctrl_done_en,
      noc_out_flit       => noc_out_req_flit(FLIT_WIDTH - 1 downto 0),
      noc_out_valid      => noc_out_req_valid,
      noc_in_ready       => noc_in_res_ready,
      ahb4_req_hsel      => ahb4_req_hsel,
      ahb4_req_haddr     => ahb4_req_haddr(ADDR_WIDTH - 1 downto 0),
      ahb4_req_hwdata    => ahb4_req_hwdata(DATA_WIDTH - 1 downto 0),
      ahb4_req_hwrite    => ahb4_req_hwrite,
      ahb4_req_hsize     => ahb4_req_hsize(2 downto 0),
      ahb4_req_hburst    => ahb4_req_hburst(2 downto 0),
      ahb4_req_hprot     => ahb4_req_hprot(3 downto 0),
      ahb4_req_htrans    => ahb4_req_htrans(1 downto 0),
      ahb4_req_hmastlock => ahb4_req_hmastlock,
      ahb4_res_hsel      => ahb4_res_hsel,
      ahb4_res_haddr     => ahb4_res_haddr(ADDR_WIDTH - 1 downto 0),
      ahb4_res_hwdata    => ahb4_res_hwdata(DATA_WIDTH - 1 downto 0),
      ahb4_res_hwrite    => ahb4_res_hwrite,
      ahb4_res_hsize     => ahb4_res_hsize(2 downto 0),
      ahb4_res_hburst    => ahb4_res_hburst(2 downto 0),
      ahb4_res_hprot     => ahb4_res_hprot(3 downto 0),
      ahb4_res_htrans    => ahb4_res_htrans(1 downto 0),
      ahb4_res_hmastlock => ahb4_res_hmastlock,
      clk                => clk,
      rst                => rst,
      ctrl_read_req      => ctrl_read_req(DMA_REQUEST_WIDTH - 1 downto 0),
      valid              => valid(TABLE_ENTRIES - 1 downto 0),
      noc_out_ready      => noc_out_req_ready,
      noc_in_flit        => noc_in_res_flit(FLIT_WIDTH - 1 downto 0),
      noc_in_valid       => noc_in_res_valid,
      ahb4_req_hrdata    => ahb4_req_hrdata(DATA_WIDTH - 1 downto 0),
      ahb4_req_hready    => ahb4_req_hready,
      ahb4_req_hresp     => ahb4_req_hresp,
      ahb4_res_hrdata    => ahb4_res_hrdata(DATA_WIDTH - 1 downto 0),
      ahb4_res_hready    => ahb4_res_hready,
      ahb4_res_hresp     => ahb4_res_hresp
    );

  -- Service network requests through the local AHB4 interface.
  u_ahb4_target : peripheral_dma_target_ahb4
    generic map (
      ADDR_WIDTH             => ADDR_WIDTH,
      DATA_WIDTH             => DATA_WIDTH,
      TABLE_ENTRIES          => TABLE_ENTRIES,
      TABLE_ENTRIES_PTRWIDTH => TABLE_ENTRIES_PTRWIDTH,
      TILEID                 => TILEID,
      NOC_PACKET_SIZE        => NOC_PACKET_SIZE
    )
    port map (
      noc_out_flit   => noc_out_res_flit(FLIT_WIDTH - 1 downto 0),
      noc_out_valid  => noc_out_res_valid,
      noc_in_ready   => noc_in_req_ready,
      ahb4_hsel      => ahb4_target_hsel,
      ahb4_haddr     => ahb4_target_haddr(ADDR_WIDTH - 1 downto 0),
      ahb4_hwdata    => ahb4_target_hwdata(DATA_WIDTH - 1 downto 0),
      ahb4_hwrite    => ahb4_target_hwrite,
      ahb4_hsize     => ahb4_target_hsize(2 downto 0),
      ahb4_hburst    => ahb4_target_hburst(2 downto 0),
      ahb4_hprot     => ahb4_target_hprot(3 downto 0),
      ahb4_htrans    => ahb4_target_htrans(1 downto 0),
      ahb4_hmastlock => ahb4_target_hmastlock,
      clk            => clk,
      rst            => rst,
      noc_out_ready  => noc_out_res_ready,
      noc_in_flit    => noc_in_req_flit(FLIT_WIDTH - 1 downto 0),
      noc_in_valid   => noc_in_req_valid,
      ahb4_hrdata    => ahb4_target_hrdata(DATA_WIDTH - 1 downto 0),
      ahb4_hready    => ahb4_target_hready,
      ahb4_hresp     => ahb4_target_hresp
    );

  -- Capture the selected bus owner on the rising clock edge.
  p_register_owner : process (clk)
  begin

    if (rising_edge(clk)) then
      if (rst = '1') then
        ahb4_arb <= AHB4_ARB_TARGET;
      else
        ahb4_arb <= nxt_ahb4_arb;
      end if;
    end if;

  end process p_register_owner;

  ahb4_arb_active <= (to_stdlogic(ahb4_arb = AHB4_ARB_REQ) and ahb4_req_hsel) or
                     (to_stdlogic(ahb4_arb = AHB4_ARB_RES) and ahb4_res_hsel) or
                     (to_stdlogic(ahb4_arb = AHB4_ARB_TARGET) and ahb4_target_hsel);

  -- Keep the current owner while its bus transaction is active.
  p_select_owner : process (ahb4_arb_active, ahb4_arb, ahb4_target_hsel, ahb4_res_hsel, ahb4_req_hsel)
  begin

    if (ahb4_arb_active = '1') then
      nxt_ahb4_arb <= ahb4_arb;
    elsif (ahb4_target_hsel = '1') then
      nxt_ahb4_arb <= AHB4_ARB_TARGET;
    elsif (ahb4_res_hsel = '1') then
      nxt_ahb4_arb <= AHB4_ARB_RES;
    elsif (ahb4_req_hsel = '1') then
      nxt_ahb4_arb <= AHB4_ARB_REQ;
    else
      nxt_ahb4_arb <= AHB4_ARB_TARGET;
    end if;

  end process p_select_owner;

  -- Route the selected request to the bus and return its response.
  p_route_bus : process (ahb4_arb, ahb4_hready, ahb4_hrdata, ahb4_hresp, ahb4_target_haddr, ahb4_target_hwdata, ahb4_target_hmastlock, ahb4_target_hsel, ahb4_target_hsize, ahb4_target_hprot, ahb4_target_hwrite, ahb4_target_htrans, ahb4_target_hburst, ahb4_res_haddr, ahb4_res_hwdata, ahb4_res_hmastlock, ahb4_res_hsel, ahb4_res_hsize, ahb4_res_hprot, ahb4_res_hwrite, ahb4_res_htrans, ahb4_res_hburst, ahb4_req_haddr, ahb4_req_hwdata, ahb4_req_hmastlock, ahb4_req_hsel, ahb4_req_hsize, ahb4_req_hprot, ahb4_req_hwrite, ahb4_req_htrans, ahb4_req_hburst)
  begin

    if (ahb4_arb = AHB4_ARB_TARGET) then
      ahb4_haddr         <= ahb4_target_haddr;
      ahb4_hwdata        <= ahb4_target_hwdata;
      ahb4_hmastlock     <= ahb4_target_hmastlock;
      ahb4_hsel          <= ahb4_target_hsel;
      ahb4_hsize         <= ahb4_target_hsize;
      ahb4_hprot         <= ahb4_target_hprot;
      ahb4_hwrite        <= ahb4_target_hwrite;
      ahb4_htrans        <= ahb4_target_htrans;
      ahb4_hburst        <= ahb4_target_hburst;
      ahb4_target_hready <= ahb4_hready;
      ahb4_target_hrdata <= ahb4_hrdata;
      ahb4_target_hresp  <= ahb4_hresp;
      ahb4_req_hready    <= '0';
      ahb4_req_hrdata    <= (others => '0');
      ahb4_req_hresp     <= HRESP_OKAY;
      ahb4_res_hready    <= '0';
      ahb4_res_hrdata    <= (others => '0');
      ahb4_res_hresp     <= HRESP_OKAY;
    elsif (ahb4_arb = AHB4_ARB_RES) then
      ahb4_haddr         <= ahb4_res_haddr;
      ahb4_hwdata        <= ahb4_res_hwdata;
      ahb4_hmastlock     <= ahb4_res_hmastlock;
      ahb4_hsel          <= ahb4_res_hsel;
      ahb4_hsize         <= ahb4_res_hsize;
      ahb4_hprot         <= ahb4_res_hprot;
      ahb4_hwrite        <= ahb4_res_hwrite;
      ahb4_htrans        <= ahb4_res_htrans;
      ahb4_hburst        <= ahb4_res_hburst;
      ahb4_res_hready    <= ahb4_hready;
      ahb4_res_hrdata    <= ahb4_hrdata;
      ahb4_res_hresp     <= ahb4_hresp;
      ahb4_req_hready    <= '0';
      ahb4_req_hrdata    <= (others => '0');
      ahb4_req_hresp     <= HRESP_OKAY;
      ahb4_target_hready <= '0';
      ahb4_target_hrdata <= (others => '0');
      ahb4_target_hresp  <= HRESP_OKAY;
    elsif (ahb4_arb = AHB4_ARB_REQ) then
      ahb4_haddr         <= ahb4_req_haddr;
      ahb4_hwdata        <= ahb4_req_hwdata;
      ahb4_hmastlock     <= ahb4_req_hmastlock;
      ahb4_hsel          <= ahb4_req_hsel;
      ahb4_hsize         <= ahb4_req_hsize;
      ahb4_hprot         <= ahb4_req_hprot;
      ahb4_hwrite        <= ahb4_req_hwrite;
      ahb4_htrans        <= ahb4_req_htrans;
      ahb4_hburst        <= ahb4_req_hburst;
      ahb4_req_hready    <= ahb4_hready;
      ahb4_req_hrdata    <= ahb4_hrdata;
      ahb4_req_hresp     <= ahb4_hresp;
      ahb4_res_hready    <= '0';
      ahb4_res_hrdata    <= (others => '0');
      ahb4_res_hresp     <= HRESP_OKAY;
      ahb4_target_hready <= '0';
      ahb4_target_hrdata <= (others => '0');
      ahb4_target_hresp  <= HRESP_OKAY;
    else
      ahb4_haddr         <= (others => '0');
      ahb4_hwdata        <= (others => '0');
      ahb4_hmastlock     <= '0';
      ahb4_hsel          <= '0';
      ahb4_hsize         <= HSIZE_WORD;
      ahb4_hprot         <= (others => '0');
      ahb4_hwrite        <= '0';
      ahb4_htrans        <= HTRANS_IDLE;
      ahb4_hburst        <= HBURST_SINGLE;
      ahb4_req_hready    <= '0';
      ahb4_req_hrdata    <= (others => '0');
      ahb4_req_hresp     <= HRESP_OKAY;
      ahb4_res_hready    <= '0';
      ahb4_res_hrdata    <= (others => '0');
      ahb4_res_hresp     <= HRESP_OKAY;
      ahb4_target_hready <= '0';
      ahb4_target_hrdata <= (others => '0');
      ahb4_target_hresp  <= HRESP_OKAY;
    end if;

  end process p_route_bus;

end rtl;

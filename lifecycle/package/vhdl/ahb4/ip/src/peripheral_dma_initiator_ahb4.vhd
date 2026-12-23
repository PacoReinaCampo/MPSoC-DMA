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
--   Stefan Wallentowitz <stefan@wallentowitz.de>
--   Paco Reina Campo <pacoreinacampo@queenfield.tech>

library ieee;
  use ieee.std_logic_1164.all;
  use ieee.numeric_std.all;
  use ieee.math_real.all;
  use work.peripheral_dma_pkg.all;

-- Initiate DMA transfers using the AHB4 data path.

entity peripheral_dma_initiator_ahb4 is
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
    clk           : in    std_logic;
    rst           : in    std_logic;
    ctrl_read_pos : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
    ctrl_read_req : in    std_logic_vector(DMA_REQUEST_WIDTH - 1 downto 0);

    -- Completion index and write enable for the request table.
    ctrl_done_pos : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
    ctrl_done_en  : out   std_logic;

    -- Entries available for arbitration.
    valid : in    std_logic_vector(TABLE_ENTRIES - 1 downto 0);

    -- NOC-Interface
    noc_out_flit  : out   std_logic_vector(FLIT_WIDTH - 1 downto 0);
    noc_out_valid : out   std_logic;
    noc_out_ready : in    std_logic;

    -- Incoming flits and flow control.
    noc_in_flit  : in    std_logic_vector(FLIT_WIDTH - 1 downto 0);
    noc_in_valid : in    std_logic;
    noc_in_ready : out   std_logic;

    -- AHB-Lite interface for L2R data fetch
    ahb4_req_hsel      : out   std_logic;
    ahb4_req_haddr     : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
    ahb4_req_hwdata    : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    ahb4_req_hwrite    : out   std_logic;
    ahb4_req_hsize     : out   std_logic_vector(2 downto 0);
    ahb4_req_hburst    : out   std_logic_vector(2 downto 0);
    ahb4_req_hprot     : out   std_logic_vector(3 downto 0);
    ahb4_req_htrans    : out   std_logic_vector(1 downto 0);
    ahb4_req_hmastlock : out   std_logic;

    -- AHB4 read data signals for the initiator read path.
    ahb4_req_hrdata : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    ahb4_req_hready : in    std_logic;
    ahb4_req_hresp  : in    std_logic;

    -- AHB-Lite interface for R2L data store
    ahb4_res_hsel      : out   std_logic;
    ahb4_res_haddr     : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
    ahb4_res_hwdata    : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    ahb4_res_hwrite    : out   std_logic;
    ahb4_res_hsize     : out   std_logic_vector(2 downto 0);
    ahb4_res_hburst    : out   std_logic_vector(2 downto 0);
    ahb4_res_hprot     : out   std_logic_vector(3 downto 0);
    ahb4_res_htrans    : out   std_logic_vector(1 downto 0);
    ahb4_res_hmastlock : out   std_logic;

    -- AHB4 read data signals for the response write path.
    ahb4_res_hrdata : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    ahb4_res_hready : in    std_logic;
    ahb4_res_hresp  : in    std_logic
  );
end peripheral_dma_initiator_ahb4;

-- Connect packet generation, local reads and response handling.

architecture rtl of peripheral_dma_initiator_ahb4 is

  component peripheral_dma_initiator_req_ahb4
    generic (
      -- Data path widths and transfer configuration.
      ADDR_WIDTH : integer := 32;
      DATA_WIDTH : integer := 32
    );
    port (
      -- Clock and reset for this interface.
      clk                : in    std_logic;
      rst                : in    std_logic;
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
      req_start          : in    std_logic;
      req_is_l2r         : in    std_logic;
      req_size           : in    std_logic_vector(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0);
      req_laddr          : in    std_logic_vector(ADDR_WIDTH - 1 downto 0);
      req_data_valid     : out   std_logic;
      req_data           : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
      req_data_ready     : in    std_logic
    );
  end component;

  component peripheral_dma_initiator_nocreq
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
      clk            : in    std_logic;
      rst            : in    std_logic;
      noc_out_flit   : out   std_logic_vector(FLIT_WIDTH - 1 downto 0);
      noc_out_valid  : out   std_logic;
      noc_out_ready  : in    std_logic;
      ctrl_read_pos  : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      ctrl_read_req  : in    std_logic_vector(DMA_REQUEST_WIDTH - 1 downto 0);
      valid          : in    std_logic_vector(TABLE_ENTRIES - 1 downto 0);
      ctrl_done_pos  : in    std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      ctrl_done_en   : in    std_logic;
      req_start      : out   std_logic;
      req_laddr      : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
      req_data_valid : in    std_logic;
      req_data_ready : out   std_logic;
      req_data       : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
      req_is_l2r     : out   std_logic;
      req_size       : out   std_logic_vector(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0)
    );
  end component;

  component peripheral_dma_initiator_nocres_ahb4
    generic (
      -- Data path widths and transfer configuration.
      ADDR_WIDTH             : integer                      := 32;
      DATA_WIDTH             : integer                      := 32;
      FLIT_WIDTH             : integer                      := 34;
      TABLE_ENTRIES          : integer                      := 4;
      TABLE_ENTRIES_PTRWIDTH : integer                      := integer(ceil(log2(real(4))));
      NOC_PACKET_SIZE        : integer                      := 16;
      STATE_WIDTH            : integer                      := 3;
      STATE_IDLE             : std_logic_vector(2 downto 0) := "000";
      STATE_GET_ADDR         : std_logic_vector(2 downto 0) := "001";
      STATE_DATA_ADDR        : std_logic_vector(2 downto 0) := "010";
      STATE_GET_SIZE         : std_logic_vector(2 downto 0) := "011";
      STATE_DATA             : std_logic_vector(2 downto 0) := "100"
    );
    port (
      -- Clock and reset for this interface.
      clk            : in    std_logic;
      rst            : in    std_logic;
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
      ahb4_hresp     : in    std_logic;
      ctrl_done_pos  : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      ctrl_done_en   : out   std_logic
    );
  end component;

  -- Local data stream for packet construction.
  signal req_data       : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal req_data_ready : std_logic;
  signal req_data_valid : std_logic;
  signal req_is_l2r     : std_logic;
  signal req_laddr      : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal req_size       : std_logic_vector(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0);
  signal req_start      : std_logic;

  -- Table index returned on transfer completion.
  signal ctrl_done_pos_sgn : std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
  signal ctrl_done_en_sgn  : std_logic;

begin

  -- Read payload data from the local AHB4 interface.
  u_ahb4_initiator_req : peripheral_dma_initiator_req_ahb4
    generic map (
      ADDR_WIDTH => ADDR_WIDTH,
      DATA_WIDTH => DATA_WIDTH
    )
    port map (
      ahb4_req_hsel      => ahb4_req_hsel,
      ahb4_req_haddr     => ahb4_req_haddr(ADDR_WIDTH - 1 downto 0),
      ahb4_req_hwdata    => ahb4_req_hwdata(DATA_WIDTH - 1 downto 0),
      ahb4_req_hwrite    => ahb4_req_hwrite,
      ahb4_req_hsize     => ahb4_req_hsize(2 downto 0),
      ahb4_req_hburst    => ahb4_req_hburst(2 downto 0),
      ahb4_req_hprot     => ahb4_req_hprot(3 downto 0),
      ahb4_req_htrans    => ahb4_req_htrans(1 downto 0),
      ahb4_req_hmastlock => ahb4_req_hmastlock,
      req_data_valid     => req_data_valid,
      req_data           => req_data(DATA_WIDTH - 1 downto 0),
      clk                => clk,
      rst                => rst,
      ahb4_req_hrdata    => ahb4_req_hrdata(DATA_WIDTH - 1 downto 0),
      ahb4_req_hready    => ahb4_req_hready,
      ahb4_req_hresp     => ahb4_req_hresp,
      req_start          => req_start,
      req_is_l2r         => req_is_l2r,
      req_size           => req_size(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0),
      req_laddr          => req_laddr(ADDR_WIDTH - 1 downto 0),
      req_data_ready     => req_data_ready
    );

  -- Select a pending transfer and build its request packets.
  u_initiator_nocreq : peripheral_dma_initiator_nocreq
    generic map (
      ADDR_WIDTH             => ADDR_WIDTH,
      DATA_WIDTH             => DATA_WIDTH,
      TABLE_ENTRIES          => TABLE_ENTRIES,
      TABLE_ENTRIES_PTRWIDTH => TABLE_ENTRIES_PTRWIDTH,
      TILEID                 => TILEID,
      NOC_PACKET_SIZE        => NOC_PACKET_SIZE
    )
    port map (
      noc_out_flit   => noc_out_flit(FLIT_WIDTH - 1 downto 0),
      noc_out_valid  => noc_out_valid,
      ctrl_read_pos  => ctrl_read_pos,
      req_start      => req_start,
      req_laddr      => req_laddr(ADDR_WIDTH - 1 downto 0),
      req_data_ready => req_data_ready,
      req_is_l2r     => req_is_l2r,
      req_size       => req_size(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0),
      clk            => clk,
      rst            => rst,
      noc_out_ready  => noc_out_ready,
      ctrl_read_req  => ctrl_read_req(DMA_REQUEST_WIDTH - 1 downto 0),
      valid          => valid(TABLE_ENTRIES - 1 downto 0),
      ctrl_done_pos  => ctrl_done_pos_sgn,
      ctrl_done_en   => ctrl_done_en_sgn,
      req_data_valid => req_data_valid,
      req_data       => req_data(DATA_WIDTH - 1 downto 0)
    );

  -- Decode incoming responses and report completed requests.
  u_ahb4_initiator_nocres : peripheral_dma_initiator_nocres_ahb4
    generic map (
      ADDR_WIDTH             => ADDR_WIDTH,
      DATA_WIDTH             => DATA_WIDTH,
      TABLE_ENTRIES          => TABLE_ENTRIES,
      TABLE_ENTRIES_PTRWIDTH => TABLE_ENTRIES_PTRWIDTH,
      NOC_PACKET_SIZE        => NOC_PACKET_SIZE
    )
    port map (
      noc_in_ready   => noc_in_ready,
      ahb4_hsel      => ahb4_res_hsel,
      ahb4_haddr     => ahb4_res_haddr(ADDR_WIDTH - 1 downto 0),
      ahb4_hwdata    => ahb4_res_hwdata(DATA_WIDTH - 1 downto 0),
      ahb4_hwrite    => ahb4_res_hwrite,
      ahb4_hsize     => ahb4_res_hsize(2 downto 0),
      ahb4_hburst    => ahb4_res_hburst(2 downto 0),
      ahb4_hprot     => ahb4_res_hprot(3 downto 0),
      ahb4_htrans    => ahb4_res_htrans(1 downto 0),
      ahb4_hmastlock => ahb4_res_hmastlock,
      ctrl_done_pos  => ctrl_done_pos_sgn,
      ctrl_done_en   => ctrl_done_en_sgn,
      clk            => clk,
      rst            => rst,
      noc_in_flit    => noc_in_flit(FLIT_WIDTH - 1 downto 0),
      noc_in_valid   => noc_in_valid,
      ahb4_hrdata    => ahb4_res_hrdata(DATA_WIDTH - 1 downto 0),
      ahb4_hready    => ahb4_res_hready,
      ahb4_hresp     => ahb4_res_hresp
    );

  ctrl_done_pos <= ctrl_done_pos_sgn;
  ctrl_done_en  <= ctrl_done_en_sgn;

end rtl;

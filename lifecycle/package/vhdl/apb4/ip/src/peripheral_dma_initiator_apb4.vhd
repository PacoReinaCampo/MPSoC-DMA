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
--              AMBA4 APB4 Bus Interface                                      --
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

-- Initiate DMA transfers using the APB4 data path.

entity peripheral_dma_initiator_apb4 is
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

    -- Control read (request) interface
    ctrl_read_pos : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
    ctrl_read_req : in    std_logic_vector(DMA_REQUEST_WIDTH - 1 downto 0);

    -- Entries available for arbitration.
    valid : in    std_logic_vector(TABLE_ENTRIES - 1 downto 0);

    -- Control write (status) interface
    ctrl_done_pos : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
    ctrl_done_en  : out   std_logic;

    -- NOC-Interface
    noc_out_flit  : out   std_logic_vector(FLIT_WIDTH - 1 downto 0);
    noc_out_valid : out   std_logic;
    noc_out_ready : in    std_logic;

    -- Incoming flits and flow control.
    noc_in_flit  : in    std_logic_vector(FLIT_WIDTH - 1 downto 0);
    noc_in_valid : in    std_logic;
    noc_in_ready : out   std_logic;

    -- APB4 interface for L2R data fetch
    apb4_req_psel    : out   std_logic;
    apb4_req_penable : out   std_logic;
    apb4_req_paddr   : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
    apb4_req_pwrite  : out   std_logic;
    apb4_req_pwdata  : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    apb4_req_pstrb   : out   std_logic_vector(3 downto 0);
    apb4_req_pprot   : out   std_logic_vector(2 downto 0);

    -- APB4 read data signals for the initiator read path.
    apb4_req_prdata  : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    apb4_req_pready  : in    std_logic;
    apb4_req_pslverr : in    std_logic;

    -- APB4 interface for R2L data store
    apb4_res_psel    : out   std_logic;
    apb4_res_penable : out   std_logic;
    apb4_res_paddr   : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
    apb4_res_pwrite  : out   std_logic;
    apb4_res_pwdata  : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    apb4_res_pstrb   : out   std_logic_vector(3 downto 0);
    apb4_res_pprot   : out   std_logic_vector(2 downto 0);

    -- APB4 read data signals for the response write path.
    apb4_res_prdata  : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    apb4_res_pready  : in    std_logic;
    apb4_res_pslverr : in    std_logic
  );
end peripheral_dma_initiator_apb4;

-- Connect packet generation, local reads and response handling.

architecture rtl of peripheral_dma_initiator_apb4 is

  component peripheral_dma_initiator_req_apb4
    generic (
      -- Data path widths and transfer configuration.
      ADDR_WIDTH : integer := 32;
      DATA_WIDTH : integer := 32
    );
    port (
      -- Clock and reset for this interface.
      clk : in    std_logic;
      rst : in    std_logic;

      -- APB4 request signals for the initiator read path.
      apb4_req_psel    : out   std_logic;
      apb4_req_penable : out   std_logic;
      apb4_req_paddr   : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
      apb4_req_pwrite  : out   std_logic;
      apb4_req_pwdata  : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
      apb4_req_pstrb   : out   std_logic_vector(3 downto 0);
      apb4_req_pprot   : out   std_logic_vector(2 downto 0);

      -- APB4 read data signals for the initiator read path.
      apb4_req_prdata  : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
      apb4_req_pready  : in    std_logic;
      apb4_req_pslverr : in    std_logic;

      -- Local transfer command and payload flow control.
      req_start      : in    std_logic;
      req_is_l2r     : in    std_logic;
      req_size       : in    std_logic_vector(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0);
      req_laddr      : in    std_logic_vector(ADDR_WIDTH - 1 downto 0);
      req_data_valid : out   std_logic;
      req_data       : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
      req_data_ready : in    std_logic
    );
  end component;

  component peripheral_dma_initiator_nocreq
    generic (
      -- Data path widths and transfer configuration.
      ADDR_WIDTH : integer := 32;
      DATA_WIDTH : integer := 32;

      -- Request table capacity and index sizing.
      TABLE_ENTRIES          : integer := 4;
      TABLE_ENTRIES_PTRWIDTH : integer := integer(log2(real(4)));
      TILEID                 : integer := 0;

      -- Maximum packet size in flits.
      NOC_PACKET_SIZE : integer := 16
    );
    port (
      -- Clock and reset for this interface.
      clk : in    std_logic;
      rst : in    std_logic;

      -- Outgoing flits and flow control.
      noc_out_flit  : out   std_logic_vector(FLIT_WIDTH - 1 downto 0);
      noc_out_valid : out   std_logic;
      noc_out_ready : in    std_logic;

      -- Index and contents of the selected descriptor.
      ctrl_read_pos : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      ctrl_read_req : in    std_logic_vector(DMA_REQUEST_WIDTH - 1 downto 0);

      -- Entries available for arbitration.
      valid : in    std_logic_vector(TABLE_ENTRIES - 1 downto 0);

      -- Completion index and write enable for the request table.
      ctrl_done_pos : in    std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      ctrl_done_en  : in    std_logic;

      -- Local transfer command and payload flow control.
      req_start      : out   std_logic;
      req_is_l2r     : out   std_logic;
      req_laddr      : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
      req_size       : out   std_logic_vector(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0);
      req_data_valid : in    std_logic;
      req_data_ready : out   std_logic;
      req_data       : in    std_logic_vector(DATA_WIDTH - 1 downto 0)
    );
  end component;

  component peripheral_dma_initiator_nocres_apb4
    generic (
      -- Data path widths and transfer configuration.
      ADDR_WIDTH : integer := 32;
      DATA_WIDTH : integer := 32;

      -- Data path widths and transfer configuration.
      FLIT_WIDTH : integer := 34;

      -- Request table capacity and index sizing.
      TABLE_ENTRIES          : integer := 4;
      TABLE_ENTRIES_PTRWIDTH : integer := integer(log2(real(4)));

      -- Maximum packet size in flits.
      NOC_PACKET_SIZE : integer := 16;

      -- Width and encodings of the transaction state.
      STATE_WIDTH       : integer                      := 3;
      STATE_IDLE        : std_logic_vector(2 downto 0) := "000";
      STATE_GET_ADDR    : std_logic_vector(2 downto 0) := "001";
      STATE_DATA_SETUP  : std_logic_vector(2 downto 0) := "010";
      STATE_GET_SIZE    : std_logic_vector(2 downto 0) := "011";
      STATE_DATA_ACCESS : std_logic_vector(2 downto 0) := "100"
    );
    port (
      -- Clock and reset for this interface.
      clk : in    std_logic;
      rst : in    std_logic;

      -- Incoming flits and flow control.
      noc_in_flit  : in    std_logic_vector(FLIT_WIDTH - 1 downto 0);
      noc_in_valid : in    std_logic;
      noc_in_ready : out   std_logic;

      -- APB4 request signals for the local bus path.
      apb4_psel    : out   std_logic;
      apb4_penable : out   std_logic;
      apb4_paddr   : out   std_logic_vector(ADDR_WIDTH - 1 downto 0);
      apb4_pwrite  : out   std_logic;
      apb4_pwdata  : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
      apb4_pstrb   : out   std_logic_vector(3 downto 0);
      apb4_pprot   : out   std_logic_vector(2 downto 0);

      -- APB4 read data signals for the local bus path.
      apb4_prdata  : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
      apb4_pready  : in    std_logic;
      apb4_pslverr : in    std_logic;

      -- Completion index and write enable for the request table.
      ctrl_done_pos : out   std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
      ctrl_done_en  : out   std_logic
    );
  end component;

  -- Local data stream for packet construction.
  signal req_data          : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal req_data_ready    : std_logic;
  signal req_data_valid    : std_logic;
  signal req_is_l2r        : std_logic;
  signal req_laddr         : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal req_size          : std_logic_vector(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0);
  signal req_start         : std_logic;
  signal ctrl_done_pos_sgn : std_logic_vector(TABLE_ENTRIES_PTRWIDTH - 1 downto 0);
  signal ctrl_done_en_sgn  : std_logic;

begin

  ctrl_done_pos <= ctrl_done_pos_sgn;
  ctrl_done_en  <= ctrl_done_en_sgn;

  -- Read payload data from the local APB4 interface.
  u_dma_initiator_req_apb4 : peripheral_dma_initiator_req_apb4
    generic map (
      ADDR_WIDTH => ADDR_WIDTH,
      DATA_WIDTH => DATA_WIDTH
    )
    port map (
      clk => clk,
      rst => rst,

      apb4_req_psel    => apb4_req_psel,
      apb4_req_penable => apb4_req_penable,
      apb4_req_paddr   => apb4_req_paddr(ADDR_WIDTH - 1 downto 0),
      apb4_req_pwrite  => apb4_req_pwrite,
      apb4_req_pwdata  => apb4_req_pwdata(DATA_WIDTH - 1 downto 0),
      apb4_req_pstrb   => apb4_req_pstrb(3 downto 0),
      apb4_req_pprot   => apb4_req_pprot(2 downto 0),

      apb4_req_prdata  => apb4_req_prdata(DATA_WIDTH - 1 downto 0),
      apb4_req_pready  => apb4_req_pready,
      apb4_req_pslverr => apb4_req_pslverr,

      req_start      => req_start,
      req_is_l2r     => req_is_l2r,
      req_size       => req_size(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0),
      req_laddr      => req_laddr(ADDR_WIDTH - 1 downto 0),
      req_data_valid => req_data_valid,
      req_data       => req_data(DATA_WIDTH - 1 downto 0),
      req_data_ready => req_data_ready
    );

  -- Select a pending transfer and build its request packets.
  u_dma_initiator_nocreq : peripheral_dma_initiator_nocreq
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

      noc_out_flit  => noc_out_flit(FLIT_WIDTH - 1 downto 0),
      noc_out_valid => noc_out_valid,
      noc_out_ready => noc_out_ready,

      ctrl_read_pos => ctrl_read_pos(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),
      ctrl_read_req => ctrl_read_req(DMA_REQUEST_WIDTH - 1 downto 0),

      valid => valid(TABLE_ENTRIES - 1 downto 0),

      ctrl_done_pos => ctrl_done_pos_sgn(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),
      ctrl_done_en  => ctrl_done_en_sgn,

      req_start      => req_start,
      req_is_l2r     => req_is_l2r,
      req_laddr      => req_laddr(ADDR_WIDTH - 1 downto 0),
      req_size       => req_size(DMA_REQFIELD_SIZE_WIDTH - 3 downto 0),
      req_data_valid => req_data_valid,
      req_data_ready => req_data_ready,
      req_data       => req_data(DATA_WIDTH - 1 downto 0)
    );

  -- Decode incoming responses and report completed requests.
  u_dma_initiator_nocres_apb4 : peripheral_dma_initiator_nocres_apb4
    generic map (
      ADDR_WIDTH             => ADDR_WIDTH,
      DATA_WIDTH             => DATA_WIDTH,
      TABLE_ENTRIES          => TABLE_ENTRIES,
      TABLE_ENTRIES_PTRWIDTH => TABLE_ENTRIES_PTRWIDTH,
      NOC_PACKET_SIZE        => NOC_PACKET_SIZE
    )
    port map (
      clk => clk,
      rst => rst,

      noc_in_flit  => noc_in_flit(FLIT_WIDTH - 1 downto 0),
      noc_in_valid => noc_in_valid,
      noc_in_ready => noc_in_ready,

      apb4_psel    => apb4_res_psel,
      apb4_penable => apb4_res_penable,
      apb4_paddr   => apb4_res_paddr(ADDR_WIDTH - 1 downto 0),
      apb4_pwrite  => apb4_res_pwrite,
      apb4_pwdata  => apb4_res_pwdata(DATA_WIDTH - 1 downto 0),
      apb4_pstrb   => apb4_res_pstrb(3 downto 0),
      apb4_pprot   => apb4_res_pprot(2 downto 0),

      apb4_prdata  => apb4_res_prdata(DATA_WIDTH - 1 downto 0),
      apb4_pready  => apb4_res_pready,
      apb4_pslverr => apb4_res_pslverr,

      ctrl_done_pos => ctrl_done_pos_sgn(TABLE_ENTRIES_PTRWIDTH - 1 downto 0),
      ctrl_done_en  => ctrl_done_en_sgn
    );

end rtl;

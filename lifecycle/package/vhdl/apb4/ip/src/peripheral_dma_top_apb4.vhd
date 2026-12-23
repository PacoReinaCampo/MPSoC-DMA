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

-- Connect the DMA request table, network and APB4 interfaces.

entity peripheral_dma_top_apb4 is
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

    -- APB4 request signals for the configuration path.
    apb4_if_psel    : in    std_logic;
    apb4_if_penable : in    std_logic;
    apb4_if_paddr   : in    std_logic_vector(ADDR_WIDTH - 1 downto 0);
    apb4_if_pwrite  : in    std_logic;
    apb4_if_pwdata  : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
    apb4_if_pstrb   : in    std_logic_vector(3 downto 0);
    apb4_if_pprot   : in    std_logic_vector(2 downto 0);

    -- APB4 read data signals for the configuration path.
    apb4_if_prdata  : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
    apb4_if_pready  : out   std_logic;
    apb4_if_pslverr : out   std_logic;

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

    -- Interrupt indications for completed requests.
    irq : out   std_logic_vector(TABLE_ENTRIES - 1 downto 0)
  );
end peripheral_dma_top_apb4;

-- Arbitrate local bus access among the request, response and target paths.

architecture rtl of peripheral_dma_top_apb4 is

  component peripheral_dma_interface_apb4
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

      -- APB4 request signals for the configuration path.
      apb4_if_psel    : in    std_logic;
      apb4_if_penable : in    std_logic;
      apb4_if_paddr   : in    std_logic_vector(ADDR_WIDTH - 1 downto 0);
      apb4_if_pwrite  : in    std_logic;
      apb4_if_pwdata  : in    std_logic_vector(DATA_WIDTH - 1 downto 0);
      apb4_if_pstrb   : in    std_logic_vector(3 downto 0);
      apb4_if_pprot   : in    std_logic_vector(2 downto 0);

      -- APB4 read data signals for the configuration path.
      apb4_if_prdata  : out   std_logic_vector(DATA_WIDTH - 1 downto 0);
      apb4_if_pready  : out   std_logic;
      apb4_if_pslverr : out   std_logic;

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

  component peripheral_dma_initiator_apb4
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

      -- APB4 request signals for the response write path.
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
  end component;

  component peripheral_dma_target_apb4
    generic (
      -- Data path widths and transfer configuration.
      ADDR_WIDTH : integer := 32;
      DATA_WIDTH : integer := 32;

      -- Data path widths and transfer configuration.
      FLIT_WIDTH         : integer                      := 34;
      STATE_WIDTH        : integer                      := 4;
      STATE_IDLE         : std_logic_vector(3 downto 0) := "0000";
      STATE_L2R_GETADDR  : std_logic_vector(3 downto 0) := "0001";
      STATE_L2R_SETUP    : std_logic_vector(3 downto 0) := "0010";
      STATE_L2R_ACCESS   : std_logic_vector(3 downto 0) := "0011";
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
      apb4_pslverr : in    std_logic
    );
  end component;

  -- Bus owner encodings for requester, responder and target.
  constant APB4_ARB_REQ    : std_logic_vector(1 downto 0) := "00";
  constant APB4_ARB_RES    : std_logic_vector(1 downto 0) := "01";
  constant APB4_ARB_TARGET : std_logic_vector(1 downto 0) := "10";

  -- APB4 request signals for the initiator read path.
  signal apb4_req_psel    : std_logic;
  signal apb4_req_penable : std_logic;
  signal apb4_req_paddr   : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal apb4_req_pwrite  : std_logic;
  signal apb4_req_pwdata  : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal apb4_req_pstrb   : std_logic_vector(3 downto 0);
  signal apb4_req_pprot   : std_logic_vector(2 downto 0);

  -- APB4 read data signals for the initiator read path.
  signal apb4_req_prdata  : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal apb4_req_pready  : std_logic;
  signal apb4_req_pslverr : std_logic;

  -- APB4 request signals for the response write path.
  signal apb4_res_psel    : std_logic;
  signal apb4_res_penable : std_logic;
  signal apb4_res_paddr   : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal apb4_res_pwrite  : std_logic;
  signal apb4_res_pwdata  : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal apb4_res_pstrb   : std_logic_vector(3 downto 0);
  signal apb4_res_pprot   : std_logic_vector(2 downto 0);

  -- APB4 read data signals for the response write path.
  signal apb4_res_prdata  : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal apb4_res_pready  : std_logic;
  signal apb4_res_pslverr : std_logic;

  -- APB4 request signals for the target path.
  signal apb4_target_psel    : std_logic;
  signal apb4_target_penable : std_logic;
  signal apb4_target_paddr   : std_logic_vector(ADDR_WIDTH - 1 downto 0);
  signal apb4_target_pwrite  : std_logic;
  signal apb4_target_pwdata  : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal apb4_target_pstrb   : std_logic_vector(3 downto 0);
  signal apb4_target_pprot   : std_logic_vector(2 downto 0);

  -- APB4 read data signals for the target path.
  signal apb4_target_prdata  : std_logic_vector(DATA_WIDTH - 1 downto 0);
  signal apb4_target_pready  : std_logic;
  signal apb4_target_pslverr : std_logic;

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
  signal apb4_arb            : std_logic_vector(1 downto 0);
  signal nxt_apb4_arb        : std_logic_vector(1 downto 0);
  signal apb4_bus_setup_done : std_logic;

  -- Internal select for the APB transaction.
  signal apb4_psel_sgn    : std_logic;
  signal apb4_penable_sgn : std_logic;

  -- Busy indication for the current bus owner.
  signal apb4_arb_active : std_logic;

begin

  ctrl_out_read_pos <= (others => '0');
  ctrl_in_read_pos  <= (others => '0');
  ctrl_write_pos    <= (others => '0');

  apb4_psel    <= apb4_psel_sgn;
  apb4_penable <= apb4_penable_sgn;

  -- Decode APB4 accesses to the DMA registers.
  u_dma_interface_apb4 : peripheral_dma_interface_apb4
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

      apb4_if_psel    => apb4_if_psel,
      apb4_if_penable => apb4_if_penable,
      apb4_if_paddr   => apb4_if_paddr(ADDR_WIDTH - 1 downto 0),
      apb4_if_pwrite  => apb4_if_pwrite,
      apb4_if_pwdata  => apb4_if_pwdata(DATA_WIDTH - 1 downto 0),
      apb4_if_pstrb   => apb4_if_pstrb(3 downto 0),
      apb4_if_pprot   => apb4_if_pprot(2 downto 0),

      apb4_if_prdata  => apb4_if_prdata(DATA_WIDTH - 1 downto 0),
      apb4_if_pready  => apb4_if_pready,
      apb4_if_pslverr => apb4_if_pslverr,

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
  u_dma_initiator_apb4 : peripheral_dma_initiator_apb4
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

      apb4_res_psel    => apb4_res_psel,
      apb4_res_penable => apb4_res_penable,
      apb4_res_paddr   => apb4_res_paddr(ADDR_WIDTH - 1 downto 0),
      apb4_res_pwrite  => apb4_res_pwrite,
      apb4_res_pwdata  => apb4_res_pwdata(DATA_WIDTH - 1 downto 0),
      apb4_res_pstrb   => apb4_res_pstrb(3 downto 0),
      apb4_res_pprot   => apb4_res_pprot(2 downto 0),

      apb4_res_prdata  => apb4_res_prdata(DATA_WIDTH - 1 downto 0),
      apb4_res_pready  => apb4_res_pready,
      apb4_res_pslverr => apb4_res_pslverr
    );

  -- Service network requests through the local APB4 interface.
  u_dma_target_apb4 : peripheral_dma_target_apb4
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

      apb4_psel    => apb4_target_psel,
      apb4_penable => apb4_target_penable,
      apb4_paddr   => apb4_target_paddr(ADDR_WIDTH - 1 downto 0),
      apb4_pwrite  => apb4_target_pwrite,
      apb4_pwdata  => apb4_target_pwdata(DATA_WIDTH - 1 downto 0),
      apb4_pstrb   => apb4_target_pstrb(3 downto 0),
      apb4_pprot   => apb4_target_pprot(2 downto 0),

      apb4_prdata  => apb4_target_prdata(DATA_WIDTH - 1 downto 0),
      apb4_pready  => apb4_target_pready,
      apb4_pslverr => apb4_target_pslverr
    );

  -- Capture the selected bus owner on the rising clock edge.
  p_register_owner : process (clk)
  begin

    if (rising_edge(clk)) then
      if (rst = '1') then
        apb4_arb            <= APB4_ARB_TARGET;
        apb4_bus_setup_done <= '0';
      else
        apb4_arb <= nxt_apb4_arb;
        if (apb4_psel_sgn = '0' or (apb4_penable_sgn = '1' and apb4_pready = '1')) then
          apb4_bus_setup_done <= '0';
        else
          apb4_bus_setup_done <= '1';
        end if;
      end if;
    end if;

  end process p_register_owner;

  apb4_arb_active <= (to_stdlogic(apb4_arb = APB4_ARB_REQ) and apb4_req_psel) or
                     (to_stdlogic(apb4_arb = APB4_ARB_RES) and apb4_res_psel) or
                     (to_stdlogic(apb4_arb = APB4_ARB_TARGET) and apb4_target_psel);

  -- Keep the current owner while its bus transaction is active.
  p_select_owner : process (apb4_arb_active, apb4_arb, apb4_target_psel, apb4_res_psel, apb4_req_psel)
  begin

    if (apb4_arb_active = '1') then
      nxt_apb4_arb <= apb4_arb;
    else
      if (apb4_target_psel = '1') then
        nxt_apb4_arb <= APB4_ARB_TARGET;
      elsif (apb4_res_psel = '1') then
        nxt_apb4_arb <= APB4_ARB_RES;
      elsif (apb4_req_psel = '1') then
        nxt_apb4_arb <= APB4_ARB_REQ;
      else
        nxt_apb4_arb <= APB4_ARB_TARGET;
      end if;
    end if;

  end process p_select_owner;

  -- Route the selected request to the bus and return its response.
  p_route_bus : process (apb4_arb, apb4_bus_setup_done, apb4_prdata, apb4_pready, apb4_pslverr,
                          apb4_target_psel, apb4_target_penable, apb4_target_paddr, apb4_target_pwrite,
                          apb4_target_pwdata, apb4_target_pstrb, apb4_target_pprot,
                          apb4_res_psel, apb4_res_penable, apb4_res_paddr, apb4_res_pwrite,
                          apb4_res_pwdata, apb4_res_pstrb, apb4_res_pprot,
                          apb4_req_psel, apb4_req_penable, apb4_req_paddr, apb4_req_pwrite,
                          apb4_req_pwdata, apb4_req_pstrb, apb4_req_pprot)
  begin

    apb4_psel_sgn       <= '0';
    apb4_penable_sgn    <= '0';
    apb4_paddr          <= (others => '0');
    apb4_pwrite         <= '0';
    apb4_pwdata         <= (others => '0');
    apb4_pstrb          <= "0000";
    apb4_pprot          <= "000";
    apb4_req_pready     <= '0';
    apb4_req_pslverr    <= '0';
    apb4_req_prdata     <= (others => '0');
    apb4_res_pready     <= '0';
    apb4_res_pslverr    <= '0';
    apb4_res_prdata     <= (others => '0');
    apb4_target_pready  <= '0';
    apb4_target_pslverr <= '0';
    apb4_target_prdata  <= (others => '0');

    if (apb4_arb = APB4_ARB_TARGET) then
      apb4_psel_sgn    <= apb4_target_psel;
      apb4_penable_sgn <= apb4_target_penable and apb4_bus_setup_done;
      apb4_paddr       <= apb4_target_paddr;
      apb4_pwrite      <= apb4_target_pwrite;
      apb4_pwdata      <= apb4_target_pwdata;
      apb4_pstrb       <= apb4_target_pstrb;
      apb4_pprot       <= apb4_target_pprot;
      if (apb4_bus_setup_done = '1') then
        apb4_target_pready <= apb4_pready;
      end if;
      apb4_target_pslverr <= apb4_pslverr;
      apb4_target_prdata  <= apb4_prdata;
    elsif (apb4_arb = APB4_ARB_RES) then
      apb4_psel_sgn    <= apb4_res_psel;
      apb4_penable_sgn <= apb4_res_penable and apb4_bus_setup_done;
      apb4_paddr       <= apb4_res_paddr;
      apb4_pwrite      <= apb4_res_pwrite;
      apb4_pwdata      <= apb4_res_pwdata;
      apb4_pstrb       <= apb4_res_pstrb;
      apb4_pprot       <= apb4_res_pprot;
      if (apb4_bus_setup_done = '1') then
        apb4_res_pready <= apb4_pready;
      end if;
      apb4_res_pslverr <= apb4_pslverr;
      apb4_res_prdata  <= apb4_prdata;
    elsif (apb4_arb = APB4_ARB_REQ) then
      apb4_psel_sgn    <= apb4_req_psel;
      apb4_penable_sgn <= apb4_req_penable and apb4_bus_setup_done;
      apb4_paddr       <= apb4_req_paddr;
      apb4_pwrite      <= apb4_req_pwrite;
      apb4_pwdata      <= apb4_req_pwdata;
      apb4_pstrb       <= apb4_req_pstrb;
      apb4_pprot       <= apb4_req_pprot;
      if (apb4_bus_setup_done = '1') then
        apb4_req_pready <= apb4_pready;
      end if;
      apb4_req_pslverr <= apb4_pslverr;
      apb4_req_prdata  <= apb4_prdata;
    end if;

  end process p_route_bus;

end rtl;

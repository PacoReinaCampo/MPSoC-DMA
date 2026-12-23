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
--              MPSoC-DMA Verification                                        --
--              Peripheral DMA DUT Wrapper                    --
--              TileLink Bus Interface                        --
--                                                                            --
--------------------------------------------------------------------------------
-- Copyright (c) 2018-2025 by the author(s)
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
  use work.peripheral_tl_pkg.all;

-- Expose the two-tile DMA fixture on the TileLink bus.

entity peripheral_dma_dut is
  port (
    -- Clock, reset and TileLink interface signals.
    clk       : in    std_logic;
    rst       : in    std_logic;
    a_opcode  : in    std_logic_vector(2 downto 0);
    a_param   : in    std_logic_vector(2 downto 0);
    a_size    : in    std_logic_vector(TL_SZW - 1 downto 0);
    a_source  : in    std_logic_vector(TL_SRCW - 1 downto 0);
    a_address : in    std_logic_vector(31 downto 0);
    a_mask    : in    std_logic_vector(TL_DBW - 1 downto 0);
    a_data    : in    std_logic_vector(31 downto 0);
    a_corrupt : in    std_logic;
    a_valid   : in    std_logic;
    a_ready   : out   std_logic;
    d_opcode  : out   std_logic_vector(2 downto 0);
    d_param   : out   std_logic_vector(2 downto 0);
    d_size    : out   std_logic_vector(TL_SZW - 1 downto 0);
    d_source  : out   std_logic_vector(TL_SRCW - 1 downto 0);
    d_sink    : out   std_logic;
    d_denied  : out   std_logic;
    d_data    : out   std_logic_vector(31 downto 0);
    d_corrupt : out   std_logic;
    d_valid   : out   std_logic;
    d_ready   : in    std_logic
  );
end entity peripheral_dma_dut;

-- Connect local memories and route packets between the two DMA tiles.

architecture rtl of peripheral_dma_dut is

  -- Words indexed by the decoded bus address.

  type mem_t is array (0 to 63) of std_logic_vector(31 downto 0);

  -- Separate local RAM arrays for the two tiles.
  signal mem0 : mem_t := (others => (others => '0'));
  signal mem1 : mem_t := (others => (others => '0'));

  -- Request and response paths between the DMA tiles.
  signal req_flit_01   : std_logic_vector(FLIT_WIDTH - 1 downto 0);
  signal res_flit_10   : std_logic_vector(FLIT_WIDTH - 1 downto 0);
  signal req_valid_01  : std_logic;
  signal req_ready_01  : std_logic;
  signal res_valid_10  : std_logic;
  signal res_ready_10  : std_logic;
  signal unused_flit_0 : std_logic_vector(FLIT_WIDTH - 1 downto 0);
  signal unused_flit_1 : std_logic_vector(FLIT_WIDTH - 1 downto 0);
  signal unused_v0     : std_logic;
  signal unused_v1     : std_logic;
  signal unused_r0     : std_logic;
  signal unused_r1     : std_logic;
  signal irq0          : std_logic_vector(3 downto 0);
  signal irq1          : std_logic_vector(3 downto 0);

  -- Select the local memory or DMA register interface.
  signal sel_dma        : std_logic;
  signal sel_mem0       : std_logic;
  signal sel_mem1       : std_logic;
  signal dma0_a_valid   : std_logic;
  signal dma0_a_ready   : std_logic;
  signal dma0_d_sink    : std_logic;
  signal dma0_d_denied  : std_logic;
  signal dma0_d_corrupt : std_logic;
  signal dma0_d_valid   : std_logic;
  signal dma0_d_opcode  : std_logic_vector(2 downto 0);
  signal dma0_d_param   : std_logic_vector(2 downto 0);
  signal dma0_d_size    : std_logic_vector(TL_SZW - 1 downto 0);
  signal dma0_d_source  : std_logic_vector(TL_SRCW - 1 downto 0);
  signal dma0_d_data    : std_logic_vector(31 downto 0);

  -- TileLink A-channel request.
  signal mem_d_valid  : std_logic                              := '0';
  signal mem_d_denied : std_logic                              := '0';
  signal mem_d_opcode : std_logic_vector(2 downto 0)           := (others => '0');
  signal mem_d_size   : std_logic_vector(TL_SZW - 1 downto 0)  := (others => '0');
  signal mem_d_source : std_logic_vector(TL_SRCW - 1 downto 0) := (others => '0');
  signal mem_d_data   : std_logic_vector(31 downto 0)          := (others => '0');

  -- Bus connections for the two DMA masters.
  signal m0_a_opcode  : std_logic_vector(2 downto 0);
  signal m0_a_param   : std_logic_vector(2 downto 0);
  signal m1_a_opcode  : std_logic_vector(2 downto 0);
  signal m1_a_param   : std_logic_vector(2 downto 0);
  signal m0_a_size    : std_logic_vector(TL_SZW - 1 downto 0);
  signal m1_a_size    : std_logic_vector(TL_SZW - 1 downto 0);
  signal m0_a_source  : std_logic_vector(TL_SRCW - 1 downto 0);
  signal m1_a_source  : std_logic_vector(TL_SRCW - 1 downto 0);
  signal m0_a_addr    : std_logic_vector(31 downto 0);
  signal m0_a_data    : std_logic_vector(31 downto 0);
  signal m1_a_addr    : std_logic_vector(31 downto 0);
  signal m1_a_data    : std_logic_vector(31 downto 0);
  signal m0_a_mask    : std_logic_vector(TL_DBW - 1 downto 0);
  signal m1_a_mask    : std_logic_vector(TL_DBW - 1 downto 0);
  signal m0_a_corrupt : std_logic;
  signal m0_a_valid   : std_logic;
  signal m0_d_ready   : std_logic;
  signal m1_a_corrupt : std_logic;
  signal m1_a_valid   : std_logic;
  signal m1_d_ready   : std_logic;
  signal m0_a_ready   : std_logic;
  signal m1_a_ready   : std_logic;

  -- Bus connections for the two DMA masters.
  signal m0_d_valid  : std_logic                              := '0';
  signal m1_d_valid  : std_logic                              := '0';
  signal m0_d_opcode : std_logic_vector(2 downto 0)           := (others => '0');
  signal m1_d_opcode : std_logic_vector(2 downto 0)           := (others => '0');
  signal m0_d_size   : std_logic_vector(TL_SZW - 1 downto 0)  := (others => '0');
  signal m1_d_size   : std_logic_vector(TL_SZW - 1 downto 0)  := (others => '0');
  signal m0_d_source : std_logic_vector(TL_SRCW - 1 downto 0) := (others => '0');
  signal m1_d_source : std_logic_vector(TL_SRCW - 1 downto 0) := (others => '0');
  signal m0_d_data   : std_logic_vector(31 downto 0)          := (others => '0');
  signal m1_d_data   : std_logic_vector(31 downto 0)          := (others => '0');

begin

  sel_dma      <= '1' when a_address(11 downto 8) = x"0" else '0';
  sel_mem0     <= '1' when a_address(11 downto 8) = x"1" else '0';
  sel_mem1     <= '1' when a_address(11 downto 8) = x"2" else '0';
  dma0_a_valid <= a_valid and sel_dma;
  m0_a_ready   <= not m0_d_valid;
  m1_a_ready   <= not m1_d_valid;

  -- Service the two tile memories and clear their contents on reset.
  p_tile_memory : process (clk)
  begin

    if rising_edge(clk) then
      if rst = '1' then
        mem0        <= (others => (others => '0'));
        mem1        <= (others => (others => '0'));
        mem_d_valid <= '0'; mem_d_denied <= '0'; mem_d_opcode <= (others => '0');
        mem_d_size  <= (others => '0'); mem_d_source <= (others => '0'); mem_d_data <= (others => '0');
        m0_d_valid  <= '0'; m0_d_opcode <= (others => '0'); m0_d_size <= (others => '0');
        m0_d_source <= (others => '0'); m0_d_data <= (others => '0');
        m1_d_valid  <= '0'; m1_d_opcode <= (others => '0'); m1_d_size <= (others => '0');
        m1_d_source <= (others => '0'); m1_d_data <= (others => '0');
      else
        if mem_d_valid = '1' and d_ready = '1' then
          mem_d_valid <= '0';
        end if;
        if a_valid = '1' and sel_dma = '0' and mem_d_valid = '0' then
          mem_d_valid  <= '1';
          mem_d_size   <= a_size;
          mem_d_source <= a_source;
          if sel_mem0 = '1' then
            mem_d_denied <= '0';
            if a_opcode = TL_A_PUT_FULL_DATA or a_opcode = TL_A_PUT_PARTIAL_DATA then
              mem0(to_integer(unsigned(a_address(7 downto 2)))) <= a_data;
              mem_d_opcode                                      <= TL_D_ACCESS_ACK;
              mem_d_data                                        <= (others => '0');
            else
              mem_d_opcode <= TL_D_ACCESS_ACK_DATA;
              mem_d_data   <= mem0(to_integer(unsigned(a_address(7 downto 2))));
            end if;
          elsif sel_mem1 = '1' then
            mem_d_denied <= '0';
            if a_opcode = TL_A_PUT_FULL_DATA or a_opcode = TL_A_PUT_PARTIAL_DATA then
              mem1(to_integer(unsigned(a_address(7 downto 2)))) <= a_data;
              mem_d_opcode                                      <= TL_D_ACCESS_ACK;
              mem_d_data                                        <= (others => '0');
            else
              mem_d_opcode <= TL_D_ACCESS_ACK_DATA;
              mem_d_data   <= mem1(to_integer(unsigned(a_address(7 downto 2))));
            end if;
          else
            mem_d_denied <= '1';
            if a_opcode = TL_A_GET then
              mem_d_opcode <= TL_D_ACCESS_ACK_DATA;
            else
              mem_d_opcode <= TL_D_ACCESS_ACK;
            end if;
            mem_d_data <= (others => '0');
          end if;
        end if;

        if m0_d_valid = '1' and m0_d_ready = '1' then
          m0_d_valid <= '0';
        end if;
        if m0_a_valid = '1' and m0_d_valid = '0' then
          m0_d_valid  <= '1';
          m0_d_size   <= m0_a_size;
          m0_d_source <= m0_a_source;
          if m0_a_opcode = TL_A_PUT_FULL_DATA or m0_a_opcode = TL_A_PUT_PARTIAL_DATA then
            mem0(to_integer(unsigned(m0_a_addr(7 downto 2)))) <= m0_a_data;
            m0_d_opcode                                       <= TL_D_ACCESS_ACK;
            m0_d_data                                         <= (others => '0');
          else
            m0_d_opcode <= TL_D_ACCESS_ACK_DATA;
            m0_d_data   <= mem0(to_integer(unsigned(m0_a_addr(7 downto 2))));
          end if;
        end if;

        if m1_d_valid = '1' and m1_d_ready = '1' then
          m1_d_valid <= '0';
        end if;
        if m1_a_valid = '1' and m1_d_valid = '0' then
          m1_d_valid  <= '1';
          m1_d_size   <= m1_a_size;
          m1_d_source <= m1_a_source;
          if m1_a_opcode = TL_A_PUT_FULL_DATA or m1_a_opcode = TL_A_PUT_PARTIAL_DATA then
            mem1(to_integer(unsigned(m1_a_addr(7 downto 2)))) <= m1_a_data;
            m1_d_opcode                                       <= TL_D_ACCESS_ACK;
            m1_d_data                                         <= (others => '0');
          else
            m1_d_opcode <= TL_D_ACCESS_ACK_DATA;
            m1_d_data   <= mem1(to_integer(unsigned(m1_a_addr(7 downto 2))));
          end if;
        end if;
      end if;
    end if;

  end process p_tile_memory;

  a_ready   <= dma0_a_ready when sel_dma = '1' else not mem_d_valid;
  d_valid   <= dma0_d_valid or mem_d_valid;
  d_opcode  <= dma0_d_opcode when dma0_d_valid = '1' else mem_d_opcode;
  d_param   <= dma0_d_param when dma0_d_valid = '1' else "000";
  d_size    <= dma0_d_size when dma0_d_valid = '1' else mem_d_size;
  d_source  <= dma0_d_source when dma0_d_valid = '1' else mem_d_source;
  d_sink    <= dma0_d_sink when dma0_d_valid = '1' else '0';
  d_denied  <= dma0_d_denied when dma0_d_valid = '1' else mem_d_denied;
  d_data    <= dma0_d_data when dma0_d_valid = '1' else mem_d_data;
  d_corrupt <= dma0_d_corrupt when dma0_d_valid = '1' else '0';

  -- Connect DMA tile 0 to its local memory and peer.
  u_dma_tile0 : entity work.peripheral_dma_top_tl
    generic map (TILEID => 0)
    port map (
      clk               => clk,
      rst               => rst,
      noc_in_req_flit   => (others => '0'),
      noc_in_req_valid  => '0',
      noc_in_req_ready  => unused_r0,
      noc_in_res_flit   => res_flit_10,
      noc_in_res_valid  => res_valid_10,
      noc_in_res_ready  => res_ready_10,
      noc_out_req_flit  => req_flit_01,
      noc_out_req_valid => req_valid_01,
      noc_out_req_ready => req_ready_01,
      noc_out_res_flit  => unused_flit_0,
      noc_out_res_valid => unused_v0,
      noc_out_res_ready => '1',
      tl_if_a_opcode    => a_opcode,
      tl_if_a_param     => a_param,
      tl_if_a_size      => a_size,
      tl_if_a_source    => a_source,
      tl_if_a_address   => a_address,
      tl_if_a_mask      => a_mask,
      tl_if_a_data      => a_data,
      tl_if_a_corrupt   => a_corrupt,
      tl_if_a_valid     => dma0_a_valid,
      tl_if_a_ready     => dma0_a_ready,
      tl_if_d_opcode    => dma0_d_opcode,
      tl_if_d_param     => dma0_d_param,
      tl_if_d_size      => dma0_d_size,
      tl_if_d_source    => dma0_d_source,
      tl_if_d_sink      => dma0_d_sink,
      tl_if_d_denied    => dma0_d_denied,
      tl_if_d_data      => dma0_d_data,
      tl_if_d_corrupt   => dma0_d_corrupt,
      tl_if_d_valid     => dma0_d_valid,
      tl_if_d_ready     => d_ready,
      tl_a_opcode       => m0_a_opcode,
      tl_a_param        => m0_a_param,
      tl_a_size         => m0_a_size,
      tl_a_source       => m0_a_source,
      tl_a_address      => m0_a_addr,
      tl_a_mask         => m0_a_mask,
      tl_a_data         => m0_a_data,
      tl_a_corrupt      => m0_a_corrupt,
      tl_a_valid        => m0_a_valid,
      tl_a_ready        => m0_a_ready,
      tl_d_opcode       => m0_d_opcode,
      tl_d_param        => "000",
      tl_d_size         => m0_d_size,
      tl_d_source       => m0_d_source,
      tl_d_sink         => '0',
      tl_d_denied       => '0',
      tl_d_data         => m0_d_data,
      tl_d_corrupt      => '0',
      tl_d_valid        => m0_d_valid,
      tl_d_ready        => m0_d_ready,
      irq               => irq0
    );

  -- Connect DMA tile 1 to its local memory and peer.
  u_dma_tile1 : entity work.peripheral_dma_top_tl
    generic map (TILEID => 1)
    port map (
      clk               => clk,
      rst               => rst,
      noc_in_req_flit   => req_flit_01,
      noc_in_req_valid  => req_valid_01,
      noc_in_req_ready  => req_ready_01,
      noc_in_res_flit   => (others => '0'),
      noc_in_res_valid  => '0',
      noc_in_res_ready  => unused_r1,
      noc_out_req_flit  => unused_flit_1,
      noc_out_req_valid => unused_v1,
      noc_out_req_ready => '1',
      noc_out_res_flit  => res_flit_10,
      noc_out_res_valid => res_valid_10,
      noc_out_res_ready => res_ready_10,
      tl_if_a_opcode    => "000",
      tl_if_a_param     => "000",
      tl_if_a_size      => (others => '0'),
      tl_if_a_source    => (others => '0'),
      tl_if_a_address   => (others => '0'),
      tl_if_a_mask      => (others => '0'),
      tl_if_a_data      => (others => '0'),
      tl_if_a_corrupt   => '0',
      tl_if_a_valid     => '0',
      tl_if_a_ready     => open,
      tl_if_d_opcode    => open,
      tl_if_d_param     => open,
      tl_if_d_size      => open,
      tl_if_d_source    => open,
      tl_if_d_sink      => open,
      tl_if_d_denied    => open,
      tl_if_d_data      => open,
      tl_if_d_corrupt   => open,
      tl_if_d_valid     => open,
      tl_if_d_ready     => '1',
      tl_a_opcode       => m1_a_opcode,
      tl_a_param        => m1_a_param,
      tl_a_size         => m1_a_size,
      tl_a_source       => m1_a_source,
      tl_a_address      => m1_a_addr,
      tl_a_mask         => m1_a_mask,
      tl_a_data         => m1_a_data,
      tl_a_corrupt      => m1_a_corrupt,
      tl_a_valid        => m1_a_valid,
      tl_a_ready        => m1_a_ready,
      tl_d_opcode       => m1_d_opcode,
      tl_d_param        => "000",
      tl_d_size         => m1_d_size,
      tl_d_source       => m1_d_source,
      tl_d_sink         => '0',
      tl_d_denied       => '0',
      tl_d_data         => m1_d_data,
      tl_d_corrupt      => '0',
      tl_d_valid        => m1_d_valid,
      tl_d_ready        => m1_d_ready,
      irq               => irq1
    );

end architecture rtl;

library ieee;
  use ieee.std_logic_1164.all;

-- Connect the vector runner to the DMA core fixture.

entity peripheral_dma_suite_design is
  port (
    -- Clock and control signals for packed vector stimulus.
    clk      : in    std_logic;
    rst      : in    std_logic;
    unit_id  : in    std_logic_vector(2 downto 0);
    stimulus : in    std_logic_vector(95 downto 0);
    response : out   std_logic_vector(95 downto 0)
  );
end peripheral_dma_suite_design;

-- Route clock, reset, unit selection and packed vectors to the fixture.

architecture rtl of peripheral_dma_suite_design is

  component peripheral_dma_vector_design is
    port (
      -- Clock and control signals for packed vector stimulus.
      clk      : in    std_logic;
      rst      : in    std_logic;
      unit_id  : in    std_logic_vector(2 downto 0);
      stimulus : in    std_logic_vector(95 downto 0);
      response : out   std_logic_vector(95 downto 0)
    );
  end component;

begin

  -- Connect the selected vector fields to the DMA fixture.
  u_dut : peripheral_dma_vector_design
    port map (clk, rst, unit_id, stimulus, response);

end rtl;

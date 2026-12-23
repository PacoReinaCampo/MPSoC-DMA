library osvvm;
  use osvvm.CoveragePkg.all;

-- Share coverage sampling and completion checks.
package peripheral_dma_coverage_pkg is

  -- Record the sampled coverage bin.

  procedure mark_bin (
    -- Update the hit count in the supplied coverage array.
    variable bins : inout CovBinType;
    -- Inputs for this DMA transaction.
    sample : integer
  );
  -- Check whether each coverage bin has a sample.

  function all_bins_covered (
    -- Coverage state or sample index for this operation.
    bins : CovBinType
  ) return boolean;

end package peripheral_dma_coverage_pkg;

package body peripheral_dma_coverage_pkg is

  -- Record the sampled coverage bin.

  procedure mark_bin (
    -- Update the hit count in the supplied coverage array.
    variable bins : inout CovBinType;
    -- Inputs for this DMA transaction.
    sample : integer
  ) is
  begin

    for index in bins'range loop

      if sample >= bins(index).BinVal(1).min and sample <= bins(index).BinVal(1).max then
        bins(index).Count := bins(index).Count + 1;
        return;
      end if;

    end loop;

    -- Require a coverage bin for the sampled value.
    a_no_dma_coverage_bin_for_sample : assert false report "No DMA coverage bin for sample " & integer'image(sample) severity failure;

  end procedure;

  -- Check whether each coverage bin has a sample.

  function all_bins_covered (
    -- Coverage state or sample index for this operation.
    bins : CovBinType
  ) return boolean is
  begin

    for index in bins'range loop

      if bins(index).Count = 0 or bins(index).Count < bins(index).AtLeast then
        return false;
      end if;

    end loop;

    return true;

  end function;

end package body peripheral_dma_coverage_pkg;

import uvm_pkg::*;
`include "uvm_macros.svh"

// Backward-compatible default test target.  Scenario specializations live in
// focused files rather than being declared inside the environment/base test.
class dma_smoke_test extends dma_base_test;
  `uvm_component_utils(dma_smoke_test)
  function new(string name = "dma_smoke_test", uvm_component parent = null);
    super.new(name, parent);
  endfunction
endclass

interface dma_irq_if #(parameter int NUM_CHANNELS = 4) (input logic pclk, input logic presetn);
  logic [NUM_CHANNELS-1:0] ch_irq;
  logic irq;
  clocking monitor_cb @(posedge pclk);
    input presetn, ch_irq, irq;
  endclocking
endinterface

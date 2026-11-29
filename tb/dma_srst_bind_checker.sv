module dma_srst_bind_checker(
  input logic aclk,
  input logic aresetn,
  input logic srst_pulse_aclk,
  input logic srst_aclk_n,
  input logic srst_ack_aclk
);
  // FS 3.3/6.8: exactly eight DMA-clock reset cycles.
  assert property (@(posedge aclk) disable iff (!aresetn)
    srst_pulse_aclk |=> (!srst_aclk_n)[*8] ##1 srst_aclk_n)
    else $error("DMA_SRST_BIND: internal soft reset was not exactly 8 aclk cycles");
  always @(posedge srst_pulse_aclk) $display("TC13_BIND srst_pulse_aclk time=%0t", $time);
  always @(posedge srst_ack_aclk) $display("TC13_BIND srst_ack_aclk time=%0t", $time);
endmodule

bind dma_top dma_srst_bind_checker u_dma_srst_bind_checker (
  .aclk(aclk), .aresetn(aresetn), .srst_pulse_aclk(srst_pulse_aclk),
  .srst_aclk_n(srst_aclk_n), .srst_ack_aclk(srst_ack_aclk)
);

// M6 TB-only observation.  dma_arb.svp is protected, but these nets are the
// direct dma_top.u_arb ports, so this samples the actual arbiter inputs and
// outputs at the DMA clock; it does not infer a winner from AXI traffic.
package dma_arb_bind_pkg;
  int unsigned simultaneous_req_03_seen;
  int unsigned simultaneous_req_seen;
  int unsigned priority_error_count;
  int unsigned first_ar_after_03_id;
  bit          first_ar_after_03_valid;
endpackage

module dma_arb_bind_checker (
  input logic       aclk,
  input logic       aresetn,
  input logic [3:0] rd_req_packed,
  input logic [3:0] rd_grant,
  input logic       rd_busy,
  input logic [3:0] arb_rd_id,
  input logic [3:0] arid_o,
  input logic       arvalid_o,
  input logic       arready_i
);
  import dma_arb_bind_pkg::*;
  bit await_first_ar_after_03;

  function automatic logic [3:0] expected_grant(input logic [3:0] req);
    if      (req[0]) expected_grant = 4'b0001;
    else if (req[1]) expected_grant = 4'b0010;
    else if (req[2]) expected_grant = 4'b0100;
    else if (req[3]) expected_grant = 4'b1000;
    else             expected_grant = 4'b0000;
  endfunction

  always @(posedge aclk or negedge aresetn) begin
    logic [3:0] want;
    if (!aresetn) begin
      simultaneous_req_03_seen = 0;
      simultaneous_req_seen = 0;
      priority_error_count = 0;
      first_ar_after_03_id = '0;
      first_ar_after_03_valid = 0;
      await_first_ar_after_03 = 0;
    end else begin
      // A grant is meaningful only while the read master is available.  The
      // exact priority encoder is checked for every multi-request decision.
      if (!rd_busy && (|rd_req_packed)) begin
        want = expected_grant(rd_req_packed);
        if ((rd_req_packed & (rd_req_packed - 1'b1)) != 0)
          simultaneous_req_seen++;
        if (rd_grant !== want || arb_rd_id !== $clog2(want)) begin
          priority_error_count++;
          $error("DMA_ARB_PRIORITY: req=%b grant=%b arb_rd_id=%0d expected_grant=%b", rd_req_packed, rd_grant, arb_rd_id, want);
        end
        if (rd_req_packed[0] && rd_req_packed[3]) begin
          simultaneous_req_03_seen++;
          $display("DMA_ARB_PRIORITY: time=%0t req=%b grant=%b winner=CH%0d", $time, rd_req_packed, rd_grant, arb_rd_id);
          if (rd_grant !== 4'b0001 || arb_rd_id !== 0) begin
            priority_error_count++;
            $error("DMA_ARB_PRIORITY: simultaneous CH0/CH3 did not grant CH0 req=%b grant=%b id=%0d", rd_req_packed, rd_grant, arb_rd_id);
          end
          await_first_ar_after_03 = 1'b1;
        end
      end
      // Auxiliary black-box correlation, deliberately not the primary
      // priority oracle: the internal simultaneous request was already seen.
      if (await_first_ar_after_03 && arvalid_o && arready_i) begin
        first_ar_after_03_id = arid_o;
        first_ar_after_03_valid = 1'b1;
        await_first_ar_after_03 = 1'b0;
        $display("DMA_ARB_PRIORITY_FIRST_AR: time=%0t ARID=%0d", $time, arid_o);
        if (arid_o != 0) begin
          priority_error_count++;
          $error("DMA_ARB_PRIORITY: first AR after simultaneous CH0/CH3 request was ID%0d, expected ID0", arid_o);
        end
      end
    end
  end
endmodule

interface apb_if #(
  parameter int ADDR_WIDTH = 12,
  parameter int DATA_WIDTH = 32
) (
  input logic pclk,
  input logic presetn
);
  logic [ADDR_WIDTH-1:0] paddr;
  logic [DATA_WIDTH-1:0] pwdata;
  logic [DATA_WIDTH-1:0] prdata;
  logic pwrite;
  logic psel;
  logic penable;
  logic pready;
  logic pslverr;

  clocking driver_cb @(posedge pclk);
    default input #1step output #0;
    output paddr;
    output pwdata;
    output pwrite;
    output psel;
    output penable;
    input prdata;
    input pready;
    input pslverr;
  endclocking

  clocking monitor_cb @(posedge pclk);
    default input #1step output #0;
    input paddr;
    input pwdata;
    input prdata;
    input pwrite;
    input psel;
    input penable;
    input pready;
    input pslverr;
  endclocking

  p_penable_requires_psel: assert property (
    @(posedge pclk) disable iff (!presetn)
      penable |-> psel
  ) else $error("APB protocol error: PENABLE is high while PSEL is low");

  p_setup_before_access: assert property (
    @(posedge pclk) disable iff (!presetn)
      (psel && penable && !$past(psel && penable)) |-> $past(psel && !penable)
  ) else $error("APB protocol error: access phase did not follow setup phase");

  p_active_control_known: assert property (
    @(posedge pclk) disable iff (!presetn)
      psel |-> !$isunknown({psel, penable, pwrite, paddr, pready})
  ) else $error("APB protocol error: X/Z on active APB control signal");

  p_write_data_known: assert property (
    @(posedge pclk) disable iff (!presetn)
      (psel && pwrite) |-> !$isunknown(pwdata)
  ) else $error("APB protocol error: X/Z on PWDATA during write transfer");

  p_read_data_known_on_complete: assert property (
    @(posedge pclk) disable iff (!presetn)
      (psel && penable && pready && !pwrite) |-> !$isunknown(prdata)
  ) else $error("APB protocol error: X/Z on PRDATA at read completion");

  p_pslverr_only_on_complete: assert property (
    @(posedge pclk) disable iff (!presetn)
      pslverr |-> (psel && penable && pready)
  ) else $error("APB protocol error: PSLVERR asserted outside completed access phase");

  c_apb_write: cover property (
    @(posedge pclk) disable iff (!presetn)
      psel && penable && pready && pwrite
  );

  c_apb_read: cover property (
    @(posedge pclk) disable iff (!presetn)
      psel && penable && pready && !pwrite
  );

endinterface

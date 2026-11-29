class apb_smoke_sequence #(
  parameter int ADDR_WIDTH = 12,
  parameter int DATA_WIDTH = 32
) extends apb_base_sequence #(ADDR_WIDTH, DATA_WIDTH);
  `uvm_object_param_utils(apb_smoke_sequence #(ADDR_WIDTH, DATA_WIDTH))

  function new(string name = "apb_smoke_sequence");
    super.new(name);
  endfunction

  task body();
    bit [DATA_WIDTH-1:0] rdata;
    bit [ADDR_WIDTH-1:0] addr_list [6];
    bit [DATA_WIDTH-1:0] data_list [6];
    addr_list[0] = 12'h004;
    data_list[0] = 32'h0000_0001;
    addr_list[1] = 12'h00c;
    data_list[1] = 32'h0000_0005;
    addr_list[2] = 12'h100;
    data_list[2] = 32'h0000_0011;
    addr_list[3] = 12'h104;
    data_list[3] = 32'h1000_0000;
    addr_list[4] = 12'h108;
    data_list[4] = 32'h2000_0000;
    addr_list[5] = 12'h10c;
    data_list[5] = 32'h0000_0040;
    apb_read(12'h000, rdata);
    if (rdata !== 32'h0002_0000) begin
      `uvm_error("APB_SMOKE_SEQUENCE", $sformatf("Version mismatch expected=0x00020000 actual=0x%0h", rdata))
    end
    foreach (addr_list[i]) begin
      apb_write(addr_list[i], data_list[i]);
      apb_read(addr_list[i], rdata);
      if (rdata !== data_list[i]) begin
        `uvm_error("APB_SMOKE_SEQUENCE", $sformatf("Readback mismatch addr=0x%0h expected=0x%0h actual=0x%0h", addr_list[i], data_list[i], rdata))
      end
    end
  endtask
endclass

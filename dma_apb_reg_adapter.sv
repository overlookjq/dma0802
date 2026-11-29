import uvm_pkg::*;
import apb_pkg::*;
class dma_apb_reg_adapter extends uvm_reg_adapter;
  `uvm_object_utils(dma_apb_reg_adapter)
  function new(string n="dma_apb_reg_adapter"); 
  super.new(n); 
  provides_responses=0; 
  supports_byte_enable=0; 
  endfunction
  virtual function uvm_sequence_item reg2bus(const ref uvm_reg_bus_op rw);
    apb_transaction #(dma_pkg::APB_AW,dma_pkg::APB_DW) t=apb_transaction#(dma_pkg::APB_AW,dma_pkg::APB_DW)::type_id::create("ral_apb");
    t.addr=rw.addr; t.data=rw.data; t.write=(rw.kind==UVM_WRITE); return t;
  endfunction
  virtual function void bus2reg(uvm_sequence_item bus_item, ref uvm_reg_bus_op rw);
    apb_transaction #(dma_pkg::APB_AW,dma_pkg::APB_DW) t; if(!$cast(t,bus_item)) `uvm_fatal("RAL_ADAPTER","not APB item");
    rw.addr=t.addr; rw.kind=t.write?UVM_WRITE:UVM_READ; rw.data=t.write?t.data:t.rdata; rw.status=t.slverr?UVM_NOT_OK:UVM_IS_OK;
  endfunction
endclass

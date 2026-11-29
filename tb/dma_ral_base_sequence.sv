import uvm_pkg::*;
`include "uvm_macros.svh"
class dma_ral_base_sequence extends apb_base_sequence #(dma_pkg::APB_AW,dma_pkg::APB_DW);
  `uvm_object_utils(dma_ral_base_sequence)
  dma_reg_block ral;
  function new(string n="dma_ral_base_sequence"); super.new(n); endfunction
  task ral_write(input uvm_reg rg, input uvm_reg_data_t v, input string reporter="RAL");
    uvm_status_e s; rg.write(s,v,UVM_FRONTDOOR,ral.default_map,this); if(s!=UVM_IS_OK) `uvm_error(reporter,$sformatf("RAL write failed %s",rg.get_full_name()));
  endtask
  task ral_read(input uvm_reg rg, output uvm_reg_data_t v, input string reporter="RAL");
    uvm_status_e s; rg.read(s,v,UVM_FRONTDOOR,ral.default_map,this); if(s!=UVM_IS_OK) `uvm_error(reporter,$sformatf("RAL read failed %s",rg.get_full_name()));
  endtask
  task check_idle(int ch); uvm_reg_data_t v; ral_read(ral.status[ch],v); if(v[0]) `uvm_fatal("RAL",$sformatf("CH%0d busy",ch)); endtask
  task wait_terminal(int ch, output bit done, output bit err, input int unsigned limit=8192);
    uvm_reg_data_t v; done=0;err=0; for(int i=0;i<limit;i++) begin ral_read(ral.status[ch],v); if(!v[0] && (v[1]||v[2])) begin done=v[1];err=v[2];return;end end
    `uvm_error("RAL",$sformatf("CH%0d terminal poll timeout",ch));
  endtask
  task clear_channel_status(int ch); ral_write(ral.int_sta[ch],32'h3); endtask
  task configure_and_start(int ch, uvm_reg_data_t ctrl); ral_write(ral.ch_ctrl[ch],ctrl & ~32'h2); ral_write(ral.ch_ctrl[ch],ctrl | 32'h2); endtask
endclass

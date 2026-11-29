import uvm_pkg::*;
`include "uvm_macros.svh"
class dma_reg32 extends uvm_reg;
 `uvm_object_utils(dma_reg32) uvm_reg_field value;
 function new(string n="dma_reg32");
 super.new(n,32,UVM_NO_COVERAGE);
 endfunction
 virtual function void build(string f="VALUE",string a="RW",uvm_reg_data_t r=0,bit v=0);
 value=uvm_reg_field::type_id::create(f);value.configure(this,32,0,a,v,r,1,1,1);
 endfunction
endclass
class dma_ctrl_reg extends uvm_reg;
 `uvm_object_utils(dma_ctrl_reg) uvm_reg_field glbl_en,srst,reserved;
 function new(string n="DMA_CTRL");
 super.new(n,32,UVM_NO_COVERAGE);
 endfunction
 function void build();
 glbl_en=uvm_reg_field::type_id::create("GLBL_EN");
 glbl_en.configure(this,1,0,"RW",0,0,1,1,1);
 srst=uvm_reg_field::type_id::create("SRST");
 srst.configure(this,1,1,"WO",0,0,1,1,1);
 reserved=uvm_reg_field::type_id::create("RESERVED");
 reserved.configure(this,30,2,"RO",0,0,1,1,1);
 endfunction
endclass
class dma_int_msk_reg extends uvm_reg;
 `uvm_object_utils(dma_int_msk_reg) uvm_reg_field mask,reserved;
 function new(string n="DMA_INT_MSK");super.new(n,32,UVM_NO_COVERAGE);endfunction
 function void build();
 mask=uvm_reg_field::type_id::create("MASK");
 mask.configure(this,4,0,"RW",0,0,1,1,1);
 reserved=uvm_reg_field::type_id::create("RESERVED");
 reserved.configure(this,28,4,"RO",0,0,1,1,1);
 endfunction
endclass
class dma_ch_ctrl_reg extends uvm_reg;
 `uvm_object_utils(dma_ch_ctrl_reg) uvm_reg_field ch_en,start,done_irq_en,err_irq_en,burst_len,reserved_3_2,reserved_7_6,reserved_31_12;
 function new(string n="CH_CTRL");super.new(n,32,UVM_NO_COVERAGE);endfunction
 function void build();ch_en=uvm_reg_field::type_id::create("CH_EN");ch_en.configure(this,1,0,"RW",0,0,1,1,1);start=uvm_reg_field::type_id::create("START");start.configure(this,1,1,"WO",0,0,1,1,1);reserved_3_2=uvm_reg_field::type_id::create("RESERVED_3_2");reserved_3_2.configure(this,2,2,"RO",0,0,1,1,1);done_irq_en=uvm_reg_field::type_id::create("DONE_IRQ_EN");done_irq_en.configure(this,1,4,"RW",0,0,1,1,1);err_irq_en=uvm_reg_field::type_id::create("ERR_IRQ_EN");err_irq_en.configure(this,1,5,"RW",0,0,1,1,1);reserved_7_6=uvm_reg_field::type_id::create("RESERVED_7_6");reserved_7_6.configure(this,2,6,"RO",0,0,1,1,1);burst_len=uvm_reg_field::type_id::create("BURST_LEN");burst_len.configure(this,4,8,"RW",0,0,1,1,1);reserved_31_12=uvm_reg_field::type_id::create("RESERVED_31_12");reserved_31_12.configure(this,20,12,"RO",0,0,1,1,1);endfunction
endclass
class dma_status_reg extends uvm_reg;
 `uvm_object_utils(dma_status_reg) uvm_reg_field busy,done,err,err_code,reserved;
 function new(string n="CH_STATUS");super.new(n,32,UVM_NO_COVERAGE);endfunction
 function void build();busy=uvm_reg_field::type_id::create("BUSY");busy.configure(this,1,0,"RO",1,0,1,1,1);done=uvm_reg_field::type_id::create("DONE");done.configure(this,1,1,"RO",1,0,1,1,1);err=uvm_reg_field::type_id::create("ERR");err.configure(this,1,2,"RO",1,0,1,1,1);err_code=uvm_reg_field::type_id::create("ERR_CODE");err_code.configure(this,4,4,"RO",1,0,1,1,1);reserved=uvm_reg_field::type_id::create("RESERVED");reserved.configure(this,24,8,"RO",0,0,1,1,1);endfunction
endclass
class dma_int_sta_reg extends uvm_reg;
 `uvm_object_utils(dma_int_sta_reg) uvm_reg_field done_int,err_int,reserved;
 function new(string n="CH_INT_STA");super.new(n,32,UVM_NO_COVERAGE);endfunction
 function void build();done_int=uvm_reg_field::type_id::create("DONE_INT");done_int.configure(this,1,0,"W1C",1,0,1,1,1);err_int=uvm_reg_field::type_id::create("ERR_INT");err_int.configure(this,1,1,"W1C",1,0,1,1,1);reserved=uvm_reg_field::type_id::create("RESERVED");reserved.configure(this,30,2,"RO",0,0,1,1,1);endfunction
endclass
class dma_xfer_cnt_reg extends uvm_reg;
 `uvm_object_utils(dma_xfer_cnt_reg) uvm_reg_field xfer_cnt,reserved;
 function new(string n="CH_XFER_CNT");super.new(n,32,UVM_NO_COVERAGE);endfunction
 function void build();xfer_cnt=uvm_reg_field::type_id::create("XFER_CNT");xfer_cnt.configure(this,16,0,"RO",1,0,1,1,1);reserved=uvm_reg_field::type_id::create("RESERVED");reserved.configure(this,16,16,"RO",0,0,1,1,1);endfunction
endclass
class dma_reg_block extends uvm_reg_block;
 `uvm_object_utils(dma_reg_block)
 dma_reg32 dma_ver,dma_int_sta,src_addr[4],dst_addr[4],x_size[4],y_size[4],src_stride[4],dst_stride[4]; 
 dma_ctrl_reg dma_ctrl; 
 dma_int_msk_reg dma_int_msk; 
 dma_ch_ctrl_reg ch_ctrl[4]; 
 dma_status_reg status[4]; 
 dma_int_sta_reg int_sta[4]; 
 dma_xfer_cnt_reg xfer_cnt[4];
 function new(string n="dma_reg_block");
 super.new(n,UVM_NO_COVERAGE);
 endfunction
 function void build(); 
 default_map=create_map("apb",0,4,UVM_LITTLE_ENDIAN,1);
  dma_ver=dma_reg32::type_id::create("DMA_VER");
  dma_ver.configure(this);
  dma_ver.build("VERSION","RO",32'h0002_0000);
  default_map.add_reg(dma_ver,'h000,"RO");
  dma_ctrl=dma_ctrl_reg::type_id::create("DMA_CTRL");
  dma_ctrl.configure(this);dma_ctrl.build();
  default_map.add_reg(dma_ctrl,'h004,"RW");
  dma_int_sta=dma_reg32::type_id::create("DMA_INT_STA");
  dma_int_sta.configure(this);dma_int_sta.build("INT_STATUS","RO",0,1);
  default_map.add_reg(dma_int_sta,'h008,"RO");
  dma_int_msk=dma_int_msk_reg::type_id::create("DMA_INT_MSK");
  dma_int_msk.configure(this);
  dma_int_msk.build();
  default_map.add_reg(dma_int_msk,'h00c,"RW");
  for(int ch=0;ch<4;ch++) begin 
    uvm_reg_addr_t b='h100+ch*'h100;
   ch_ctrl[ch]=dma_ch_ctrl_reg::type_id::create($sformatf("CH%0d_CTRL",ch));
   ch_ctrl[ch].configure(this);ch_ctrl[ch].build();
   default_map.add_reg(ch_ctrl[ch],b,"RW");
   src_addr[ch]=dma_reg32::type_id::create($sformatf("CH%0d_SRC_ADDR",ch));
   src_addr[ch].configure(this);src_addr[ch].build("SRC_ADDR");
   default_map.add_reg(src_addr[ch],b+'h04,"RW");
   dst_addr[ch]=dma_reg32::type_id::create($sformatf("CH%0d_DST_ADDR",ch));
   dst_addr[ch].configure(this);dst_addr[ch].build("DST_ADDR");
   default_map.add_reg(dst_addr[ch],b+'h08,"RW");
   x_size[ch]=dma_reg32::type_id::create($sformatf("CH%0d_X_SIZE",ch));
   x_size[ch].configure(this);
   x_size[ch].build("X_SIZE");
   default_map.add_reg(x_size[ch],b+'h0c,"RW");
   y_size[ch]=dma_reg32::type_id::create($sformatf("CH%0d_Y_SIZE",ch));
   y_size[ch].configure(this);y_size[ch].build("Y_SIZE","RW",1);
   default_map.add_reg(y_size[ch],b+'h10,"RW");
   src_stride[ch]=dma_reg32::type_id::create($sformatf("CH%0d_SRC_STRIDE",ch));
   src_stride[ch].configure(this);src_stride[ch].build("SRC_STRIDE");
   default_map.add_reg(src_stride[ch],b+'h14,"RW");
   dst_stride[ch]=dma_reg32::type_id::create($sformatf("CH%0d_DST_STRIDE",ch));
   dst_stride[ch].configure(this);dst_stride[ch].build("DST_STRIDE");
   default_map.add_reg(dst_stride[ch],b+'h18,"RW");
   status[ch]=dma_status_reg::type_id::create($sformatf("CH%0d_STATUS",ch));
   status[ch].configure(this);status[ch].build();default_map.add_reg(status[ch],b+'h1c,"RO");
   int_sta[ch]=dma_int_sta_reg::type_id::create($sformatf("CH%0d_INT_STA",ch));
   int_sta[ch].configure(this);int_sta[ch].build();
   default_map.add_reg(int_sta[ch],b+'h20,"RW");
   xfer_cnt[ch]=dma_xfer_cnt_reg::type_id::create($sformatf("CH%0d_XFER_CNT",ch));
   xfer_cnt[ch].configure(this);xfer_cnt[ch].build();
   default_map.add_reg(xfer_cnt[ch],b+'h24,"RO");
  end
 endfunction
endclass

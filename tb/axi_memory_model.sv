class axi_memory_model #(
  parameter int ADDR_WIDTH = 32,
  parameter int DATA_WIDTH = 64,
  parameter int MEM_DEPTH  = 2048
) extends uvm_object;
  localparam int STRB_WIDTH     = DATA_WIDTH / 8;
  localparam int BYTES_PER_WORD = DATA_WIDTH / 8;

  // The DMA source and destination are deliberately different address
  // regions.  This makes an accidental read from destination or write back
  // into source visible immediately instead of silently passing in one flat
  // memory array.
  localparam int SRC_MEM_DEPTH    = MEM_DEPTH / 2;
  localparam int DST_MEM_DEPTH    = MEM_DEPTH - SRC_MEM_DEPTH;
  localparam int SRC_REGION_BYTES = SRC_MEM_DEPTH * BYTES_PER_WORD;
  localparam int DST_REGION_BYTES = DST_MEM_DEPTH * BYTES_PER_WORD;
  localparam bit [ADDR_WIDTH-1:0] SRC_BASE = '0;
  localparam bit [ADDR_WIDTH-1:0] DST_BASE = SRC_BASE + SRC_REGION_BYTES;

  bit [DATA_WIDTH-1:0] src_mem [SRC_MEM_DEPTH];
  bit [DATA_WIDTH-1:0] dst_mem [DST_MEM_DEPTH];

  `uvm_object_param_utils(axi_memory_model #(ADDR_WIDTH, DATA_WIDTH, MEM_DEPTH))

  // 名称：构造函数；功能：创建并随机初始化可复现的 AXI memory；用于：axi_config 默认创建 memory；类型：UVM object 构造函数。
  function new(string name = "axi_memory_model");
    super.new(name);
    // $urandom is seeded by the simulator/UVM seed, so the image is
    // repeatable for a given +ntb_random_seed.
    foreach (src_mem[i]) src_mem[i] = {$urandom(), $urandom()};
    foreach (dst_mem[i]) dst_mem[i] = {$urandom(), $urandom()};
  endfunction

  // Stable, address-unique source data and a visibly different destination
  // image make source/destination region mix-ups deterministic.
  // 名称：initialize_dma_pattern；功能：初始化独立 source/destination 区域；用于：test 在传输前初始化 memory；类型：普通成员函数。
  function void initialize_dma_pattern();
    foreach (src_mem[i]) src_mem[i] = {32'hd00d_0000 | i, 32'h5a5a_0000 ^ (i * 32'h0101)};
    foreach (dst_mem[i]) dst_mem[i] = {32'hde57_0000 | i, 32'ha5a5_0000 ^ (i * 32'h0101)};
  endfunction

  function automatic bit in_source_region(bit [ADDR_WIDTH-1:0] addr);
    return addr >= SRC_BASE && addr < (SRC_BASE + SRC_REGION_BYTES);
  endfunction

  function automatic bit in_destination_region(bit [ADDR_WIDTH-1:0] addr);
    return addr >= DST_BASE && addr < (DST_BASE + DST_REGION_BYTES);
  endfunction

  function automatic int unsigned source_index(bit [ADDR_WIDTH-1:0] addr);
    return (addr - SRC_BASE) / BYTES_PER_WORD;
  endfunction

  function automatic int unsigned destination_index(bit [ADDR_WIDTH-1:0] addr);
    return (addr - DST_BASE) / BYTES_PER_WORD;
  endfunction

  // 名称：read_source_word；功能：由参考模型读取 source 区的完整 word；类型：普通成员函数。
  function bit [DATA_WIDTH-1:0] read_source_word(bit [ADDR_WIDTH-1:0] addr);
    if ((addr % BYTES_PER_WORD) != 0 || !in_source_region(addr)) begin
      `uvm_error("AXI_MEMORY", $sformatf("Reference read outside source region: 0x%0h", addr))
      return '0;
    end
    return src_mem[source_index(addr)];
  endfunction

  // 名称：read_destination_word；功能：由 scoreboard 读取 destination 区的完整 word；类型：普通成员函数。
  function bit [DATA_WIDTH-1:0] read_destination_word(bit [ADDR_WIDTH-1:0] addr);
    if ((addr % BYTES_PER_WORD) != 0 || !in_destination_region(addr)) begin
      `uvm_error("AXI_MEMORY", $sformatf("Scoreboard read outside destination region: 0x%0h", addr))
      return '0;
    end
    return dst_mem[destination_index(addr)];
  endfunction

  // 名称：supported_access；功能：判断 size/burst 是否属于本 BFM 支持的访问；用于：read_beat/write_beat 的输入检查；类型：普通自动函数。
  function automatic bit supported_access(
    bit [2:0] size,
    axi_burst_e burst
  );
    return ((1 << size) == BYTES_PER_WORD) &&
           ((burst == AXI_BURST_INCR) || (burst == AXI_BURST_FIXED));
  endfunction

  // 名称：beat_addr；功能：计算某 burst beat 的实际地址；用于：read_beat/write_beat；类型：普通自动函数。
  function automatic bit [ADDR_WIDTH-1:0] beat_addr(
    bit [ADDR_WIDTH-1:0] base_addr,
    bit [2:0]            size,
    axi_burst_e          burst,
    int unsigned         beat
  );
    if (burst == AXI_BURST_FIXED)
      return base_addr;
    return base_addr + beat * (1 << size);
  endfunction

  // 名称：read_beat；功能：执行一次 BFM 读 beat 并返回数据/RRESP；用于：AXI driver 驱动 R channel；类型：普通成员函数。
  function void read_beat(
    bit [ADDR_WIDTH-1:0] base_addr,
    bit [2:0]            size,
    axi_burst_e          burst,
    int unsigned         beat,
    output bit [DATA_WIDTH-1:0] data,
    output axi_resp_e    rresp
  );
    bit [ADDR_WIDTH-1:0] addr;

    data = '0;
    if (!supported_access(size, burst)) begin
      rresp = AXI_RESP_SLVERR;
      `uvm_warning("AXI_MEMORY", "Unsupported read SIZE/BURST")
      return;
    end
    addr = beat_addr(base_addr, size, burst, beat);
    if ((addr % BYTES_PER_WORD) != 0) begin
      rresp = AXI_RESP_SLVERR;
      `uvm_warning("AXI_MEMORY", $sformatf("Unaligned read address 0x%0h", addr))
      return;
    end
    if (!in_source_region(addr)) begin
      rresp = AXI_RESP_DECERR;
      `uvm_warning("AXI_MEMORY", $sformatf("Read address 0x%0h is outside source region", addr))
      return;
    end
    data = src_mem[source_index(addr)];
    rresp = AXI_RESP_OKAY;
  endfunction

  // 名称：write_beat；功能：按 WSTRB 写入一次 BFM 写 beat 并返回将用于 B 通道的 BRESP；用于：AXI driver 接收 W channel；类型：普通成员函数。
  function void write_beat(
    bit [ADDR_WIDTH-1:0] base_addr,
    bit [2:0]            size,
    axi_burst_e          burst,
    int unsigned         beat,
    bit [DATA_WIDTH-1:0] data,
    bit [STRB_WIDTH-1:0] strb,
    output axi_resp_e    bresp
  );
    bit [ADDR_WIDTH-1:0] addr;

    if (!supported_access(size, burst)) begin
      bresp = AXI_RESP_SLVERR;
      `uvm_warning("AXI_MEMORY", "Unsupported write SIZE/BURST")
      return;
    end
    addr = beat_addr(base_addr, size, burst, beat);
    if ((addr % BYTES_PER_WORD) != 0) begin
      bresp = AXI_RESP_SLVERR;
      `uvm_warning("AXI_MEMORY", $sformatf("Unaligned write address 0x%0h", addr))
      return;
    end
    if (!in_destination_region(addr)) begin
      bresp = AXI_RESP_DECERR;
      `uvm_warning("AXI_MEMORY", $sformatf("Write address 0x%0h is outside destination region", addr))
      return;
    end
    for (int unsigned byte_index = 0; byte_index < STRB_WIDTH; byte_index++) begin
      if (strb[byte_index]) dst_mem[destination_index(addr)][8*byte_index +: 8] = data[8*byte_index +: 8];
    end
    bresp = AXI_RESP_OKAY;
  endfunction
endclass

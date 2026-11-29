// =========================================================================================
// REServed CSR toggle-bin exclusions (URG -elfile)
// Basis: spec/RTL owner confirmation (email/oral); no FS reserved-bit
// text was available at the time of this file.
// ExclMode: default
//===========================================================================================
INSTANCE: dma_tb_top.u_dut.u_csr
Toggle dma_ctrl_r [31:2]
Toggle dma_int_msk_r [31:4]

// Structural constraints: BFM windows, 4-channel ID width, and word-aligned CSR decode.
INSTANCE: dma_tb_top.u_dut.u_csr
Toggle reg_off [1:0]

INSTANCE: dma_tb_top.u_dut
Toggle arb_rd_len [7:4]
Toggle arb_wr_len [7:4]
Toggle arb_rd_id [3:2]
Toggle arb_wr_id [3:2]
Toggle arb_rd_addr [31:14]
Toggle arb_wr_addr [31:15]
Toggle arb_wr_addr [14]
Toggle csr_ch_cfg[0].y_size [15:10]
Toggle csr_ch_cfg[0].x_size [15:10]
Toggle csr_ch_cfg[0].dst_addr [31:14]
Toggle csr_ch_cfg[0].dst_addr [13]
Toggle csr_ch_cfg[0].src_addr [31:13]
Toggle csr_ch_cfg[1].y_size [15:10]
Toggle csr_ch_cfg[1].x_size [15:10]
Toggle csr_ch_cfg[1].dst_addr [31:14]
Toggle csr_ch_cfg[1].dst_addr [13]
Toggle csr_ch_cfg[1].src_addr [31:13]
Toggle csr_ch_cfg[2].y_size [15:10]
Toggle csr_ch_cfg[2].x_size [15:10]
Toggle csr_ch_cfg[2].dst_addr [31:14]
Toggle csr_ch_cfg[2].dst_addr [13]
Toggle csr_ch_cfg[2].src_addr [31:13]
Toggle csr_ch_cfg[3].y_size [15:10]
Toggle csr_ch_cfg[3].x_size [15:10]
Toggle csr_ch_cfg[3].dst_addr [31:14]
Toggle csr_ch_cfg[3].dst_addr [13]
Toggle csr_ch_cfg[3].src_addr [31:13]
Toggle cfg_aclk[0].y_size [15:10]
Toggle cfg_aclk[0].x_size [15:10]
Toggle cfg_aclk[0].dst_addr [31:14]
Toggle cfg_aclk[0].dst_addr [13]
Toggle cfg_aclk[0].src_addr [31:13]
Toggle cfg_aclk[1].y_size [15:10]
Toggle cfg_aclk[1].x_size [15:10]
Toggle cfg_aclk[1].dst_addr [31:14]
Toggle cfg_aclk[1].dst_addr [13]
Toggle cfg_aclk[1].src_addr [31:13]
Toggle cfg_aclk[2].y_size [15:10]
Toggle cfg_aclk[2].x_size [15:10]
Toggle cfg_aclk[2].dst_addr [31:14]
Toggle cfg_aclk[2].dst_addr [13]
Toggle cfg_aclk[2].src_addr [31:13]
Toggle cfg_aclk[3].y_size [15:10]
Toggle cfg_aclk[3].x_size [15:10]
Toggle cfg_aclk[3].dst_addr [31:14]
Toggle cfg_aclk[3].dst_addr [13]
Toggle cfg_aclk[3].src_addr [31:13]

// Fixed destination BFM partition is 8-byte aligned: dst_addr[3] is structurally zero.
INSTANCE: dma_tb_top.u_dut
Toggle csr_ch_cfg[0].dst_addr [3]
Toggle csr_ch_cfg[1].dst_addr [3]
Toggle csr_ch_cfg[2].dst_addr [3]
Toggle csr_ch_cfg[3].dst_addr [3]
Toggle cfg_aclk[0].dst_addr [3]
Toggle cfg_aclk[1].dst_addr [3]
Toggle cfg_aclk[2].dst_addr [3]
Toggle cfg_aclk[3].dst_addr [3]


// Additional structural port-view exclusions: fixed BFM partitions, word-aligned APB,
// four-channel AXI IDs, fixed 64-bit beats, and fixed BFM address windows.
// u_csr port view of the existing fixed-destination dst_addr[3] conclusion.
INSTANCE: dma_tb_top.u_dut.u_csr
Toggle ch_cfg_o[0].dst_addr [3]
Toggle ch_cfg_o[1].dst_addr [3]
Toggle ch_cfg_o[2].dst_addr [3]
Toggle ch_cfg_o[3].dst_addr [3]
// APB BFM constrains every request to word alignment.
Toggle paddr_i [1:0]

// dma_top port view of that same APB constraint, AXI fixed-width and BFM-window constraints.
INSTANCE: dma_tb_top.u_dut
Toggle paddr_i [1:0]
Toggle arid_o [3:2]
Toggle awid_o [3:2]
Toggle rid_i [3:2]
Toggle bid_i [3:2]
Toggle araddr_o [31:13]
Toggle awaddr_o [31:13]
Toggle arlen_o [7:4]
Toggle awlen_o [7:4]
Toggle araddr_o [2:0]
Toggle awaddr_o [2:0]

// =============================================================================
// File        : dma_apb_csr.sv
// Description : APB slave + CSR registers for 2D-DMA
// =============================================================================
module dma_apb_csr
  import dma_pkg::*;
(
  input  logic              pclk,
  input  logic              presetn,
  input  logic              psel_i,
  input  logic              penable_i,
  input  logic              pwrite_i,
  input  logic [APB_AW-1:0] paddr_i,
  input  logic [APB_DW-1:0] pwdata_i,
  output logic [APB_DW-1:0] prdata_o,
  output logic              pready_o,
  output logic              pslverr_o,

  output ch_cfg_t           ch_cfg_o      [NUM_CH],
  output logic              start_pulse_o [NUM_CH],

  input  logic              done_pulse_i [NUM_CH],
  input  logic              err_pulse_i  [NUM_CH],
  input  logic [3:0]        err_code_i   [NUM_CH],
  input  logic              busy_sync_i  [NUM_CH],

  input  logic [15:0]       xfer_cnt_i    [NUM_CH],
  input  logic              srst_ack_i,

  output logic              glbl_en_o,
  output logic              srst_pulse_o,

  output logic [NUM_CH-1:0] ch_irq_o,
  output logic              irq_o
);

  // ── APB qualifiers ────────────────────────────────────────────
  logic apb_wr_en;
  assign apb_wr_en = psel_i & penable_i & pwrite_i;
  assign pready_o  = 1'b1;

  logic [7:0] reg_off;
  assign reg_off = {paddr_i[7:2], 2'b00};

  logic ch_wr_en [NUM_CH];
  genvar gv;
  generate
    for (gv = 0; gv < NUM_CH; gv++) begin : CH_WR_EN_GEN
      assign ch_wr_en[gv] = apb_wr_en &&
                             (paddr_i >= CH_BASE[gv]) &&
                             (paddr_i <  CH_BASE[gv] + 12'h100);
    end
  endgenerate

  // ── Global registers ──────────────────────────────────────────
  logic [APB_DW-1:0] dma_ctrl_r;
  logic [APB_DW-1:0] dma_int_msk_r;

  assign glbl_en_o    = dma_ctrl_r[0];
  assign srst_pulse_o = apb_wr_en && (paddr_i == DMA_CTRL_ADDR) && pwdata_i[1];

  always_ff @(posedge pclk or negedge presetn) begin
    if (!presetn) begin
      dma_ctrl_r    <= '0;
      dma_int_msk_r <= '0;
    end else begin
      // SRST bit[1]: sticky set by SW write, cleared by ACK
      if (srst_ack_i)
        dma_ctrl_r[1] <= 1'b0;
      else if (apb_wr_en && paddr_i == DMA_CTRL_ADDR && pwdata_i[1])
        dma_ctrl_r[1] <= 1'b1;
      // Remaining register writes (bit[1] excluded from case to avoid conflict)
      if (apb_wr_en) begin
        case (paddr_i)
          DMA_CTRL_ADDR: begin
            dma_ctrl_r[31:2] <= pwdata_i[31:2];
            dma_ctrl_r[0]    <= pwdata_i[0];
          end
          DMA_INT_MSK_ADDR: dma_int_msk_r <= pwdata_i;
          default: ;
        endcase
      end
    end
  end

  // ── Per-channel registers (module-level arrays) ───────────────
  logic [APB_DW-1:0] ch_ctrl_r       [NUM_CH];
  logic [APB_DW-1:0] ch_src_addr_r   [NUM_CH];
  logic [APB_DW-1:0] ch_dst_addr_r   [NUM_CH];
  logic [APB_DW-1:0] ch_x_size_r     [NUM_CH];
  logic [APB_DW-1:0] ch_y_size_r     [NUM_CH];
  logic [APB_DW-1:0] ch_src_stride_r [NUM_CH];
  logic [APB_DW-1:0] ch_dst_stride_r [NUM_CH];
  logic [1:0]        ch_int_sta_r    [NUM_CH];
  logic [1:0]        ch_status_r     [NUM_CH]; // DONE[0] ERR[1] – independent of INT_STA
  logic [3:0]        ch_err_code_r   [NUM_CH];

  // Module-level: 1-cycle delayed err_pulse (avoid local var in generate)
  logic              err_pulse_d1_r  [NUM_CH];
  // busy_sync_i comes directly from 2FF output (ff2_q); ch_status_r[DONE] is set
  // one pclk AFTER done_pulse fires. Delay busy by 1 pclk so both appear in the
  // APB read mux at the same pipeline depth, closing the BUSY=0/DONE=0 window.
  logic              busy_sync_d1_r  [NUM_CH];
  // Module-level: start_pulse combinational (avoid logic decl in generate)
  logic              start_pulse_comb_r [NUM_CH];

  generate
    for (gv = 0; gv < NUM_CH; gv++) begin : CH_REGS

      // ── Main register file ──────────────────────────────────────
      always_ff @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
          ch_ctrl_r[gv]       <= '0;
          ch_src_addr_r[gv]   <= '0;
          ch_dst_addr_r[gv]   <= '0;
          ch_x_size_r[gv]     <= '0;
          ch_y_size_r[gv]     <= 32'h1;
          ch_src_stride_r[gv] <= '0;
          ch_dst_stride_r[gv] <= '0;
          ch_err_code_r[gv]   <= '0;
        end else begin
          // err_code: captured 1 pclk after pulse so CDC NBA is settled
          if (err_pulse_d1_r[gv]) ch_err_code_r[gv] <= err_code_i[gv];

          if(start_pulse_comb_r[gv]) ch_err_code_r[gv] <= '0;

          if (ch_wr_en[gv]) begin
            case (reg_off)
              CH_CTRL_OFF:       ch_ctrl_r[gv]       <= {pwdata_i[31:2], 1'b0, pwdata_i[0]};
              CH_SRC_ADDR_OFF:   ch_src_addr_r[gv]   <= pwdata_i;
              CH_DST_ADDR_OFF:   ch_dst_addr_r[gv]   <= pwdata_i;
              CH_X_SIZE_OFF:     ch_x_size_r[gv]     <= pwdata_i;
              CH_Y_SIZE_OFF:     ch_y_size_r[gv]     <= pwdata_i;
              CH_SRC_STRIDE_OFF: ch_src_stride_r[gv] <= pwdata_i;
              CH_DST_STRIDE_OFF: ch_dst_stride_r[gv] <= pwdata_i;
              default: ;
            endcase
          end
        end
      end


      // ── W1C interrupt status ────────────────────────────────────
      always_ff @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
          ch_int_sta_r[gv] <= 2'b00;
        end else begin
          if (done_pulse_i[gv]) ch_int_sta_r[gv][0] <= 1'b1;
          if (err_pulse_i[gv])  ch_int_sta_r[gv][1] <= 1'b1;
          if (ch_wr_en[gv] && reg_off == CH_INT_STA_OFF)
            ch_int_sta_r[gv] <= ch_int_sta_r[gv] & ~pwdata_i[1:0];
        end
      end

      // ── Independent STATUS sticky bits (DONE[0], ERR[1]) ───────
      // Separate from ch_int_sta_r: clearing INT_STA does not clear STATUS.
      // Cleared by W1C write to CH_STATUS_OFF or by start of new transfer.
      always_ff @(posedge pclk or negedge presetn) begin
        if (!presetn) begin
          ch_status_r[gv] <= 2'b00;
        end else begin
          // W1C: pwdata[2]=ERR clear, pwdata[1]=DONE clear
          if (ch_wr_en[gv] && reg_off == CH_INT_STA_OFF)
            ch_status_r[gv] <= ch_status_r[gv] & ~{pwdata_i[1], pwdata_i[0]};
          // Auto-clear on new transfer start
          if (start_pulse_comb_r[gv])
            ch_status_r[gv] <= 2'b00;
          // Hardware set (highest priority, overrides clear in same cycle)
          if (done_pulse_i[gv]) ch_status_r[gv][0] <= 1'b1;
          if (err_pulse_i[gv])  ch_status_r[gv][1] <= 1'b1;
        end
      end

      // ── err_pulse delayed by 1 pclk ────────────────────────────
      // Fixes: err_code_pclk_o NBA not yet visible when pulse arrives
      always_ff @(posedge pclk or negedge presetn) begin
        if (!presetn) err_pulse_d1_r[gv] <= 1'b0;
        else          err_pulse_d1_r[gv] <= err_pulse_i[gv];
      end

      // ── start_pulse: delayed 1 pclk so ch_ctrl_r is stable ─────
      always_comb begin
        start_pulse_comb_r[gv] = apb_wr_en & ch_wr_en[gv] &
                                  (reg_off == CH_CTRL_OFF) & pwdata_i[1];
      end

      always_ff @(posedge pclk or negedge presetn) begin
        if (!presetn) start_pulse_o[gv] <= 1'b0;
        else begin
          start_pulse_o[gv] <= start_pulse_comb_r[gv];
          if (start_pulse_comb_r[gv]) begin
            // `ifndef SYNTHESIS
            // $display("[%0t][CSR] CH%0d start_pulse fired: xsz=%0d ysz=%0d burst=%0d src=0x%08x dst=0x%08x",
            //   $time, gv,
            //   ch_x_size_r[gv][15:0], ch_y_size_r[gv][15:0],
            //   ch_ctrl_r[gv][11:8], ch_src_addr_r[gv], ch_dst_addr_r[gv]);
            // `endif
          end
        end
      end

      // ── ch_cfg_o (combinational) ────────────────────────────────
      always_comb begin
        ch_cfg_o[gv].src_addr    = ch_src_addr_r[gv];
        ch_cfg_o[gv].dst_addr    = ch_dst_addr_r[gv];
        ch_cfg_o[gv].x_size      = ch_x_size_r[gv][15:0];
        ch_cfg_o[gv].y_size      = ch_y_size_r[gv][15:0];
        ch_cfg_o[gv].src_stride  = $signed(ch_src_stride_r[gv]);
        ch_cfg_o[gv].dst_stride  = $signed(ch_dst_stride_r[gv]);
        ch_cfg_o[gv].burst_len   = ch_ctrl_r[gv][11:8];
        ch_cfg_o[gv].done_irq_en = ch_ctrl_r[gv][4];
        ch_cfg_o[gv].err_irq_en  = ch_ctrl_r[gv][5];
      end

    end // CH_REGS
  endgenerate

  // ── busy_sync 1-pclk delay (equalise read-mux pipeline depth with ch_status_r) ─
  always_ff @(posedge pclk or negedge presetn) begin
    if (!presetn) begin
      for (int i = 0; i < NUM_CH; i++) busy_sync_d1_r[i] <= 1'b0;
    end else begin
      for (int i = 0; i < NUM_CH; i++) busy_sync_d1_r[i] <= busy_sync_i[i];
    end
  end

  // ── Interrupt generation ──────────────────────────────────────
  generate
    for (gv = 0; gv < NUM_CH; gv++) begin : IRQ_GEN
      assign ch_irq_o[gv] = (ch_int_sta_r[gv][0] & ch_ctrl_r[gv][4]) |
                              (ch_int_sta_r[gv][1] & ch_ctrl_r[gv][5]);
    end
  endgenerate
  assign irq_o = |(ch_irq_o & ~dma_int_msk_r[NUM_CH-1:0]);

  // ── APB read mux ──────────────────────────────────────────────
  logic [APB_DW-1:0] rd_data;
  logic              rd_valid;

  always_comb begin
    rd_data  = '0;
    rd_valid = 1'b1;
    case (paddr_i)
      DMA_VER_ADDR:     rd_data = 32'h0002_0000;
      DMA_CTRL_ADDR:    rd_data = dma_ctrl_r;
      DMA_INT_STA_ADDR: begin
        for (int i = 0; i < NUM_CH; i++)
          rd_data[i*2 +: 2] = ch_int_sta_r[i];
      end
      DMA_INT_MSK_ADDR: rd_data = dma_int_msk_r;
      default: begin
        rd_valid = 1'b0;
        for (int i = 0; i < NUM_CH; i++) begin
          if ((paddr_i >= CH_BASE[i]) && (paddr_i < CH_BASE[i] + 12'h100)) begin
            rd_valid = 1'b1;
            case (reg_off)
              CH_CTRL_OFF:       rd_data = ch_ctrl_r[i];
              CH_SRC_ADDR_OFF:   rd_data = ch_src_addr_r[i];
              CH_DST_ADDR_OFF:   rd_data = ch_dst_addr_r[i];
              CH_X_SIZE_OFF:     rd_data = ch_x_size_r[i];
              CH_Y_SIZE_OFF:     rd_data = ch_y_size_r[i];
              CH_SRC_STRIDE_OFF: rd_data = ch_src_stride_r[i];
              CH_DST_STRIDE_OFF: rd_data = ch_dst_stride_r[i];
              CH_STATUS_OFF: begin
                rd_data[0]   = busy_sync_d1_r[i];
                rd_data[1]   = ch_status_r[i][0]; // DONE – independent of INT_STA
                rd_data[2]   = ch_status_r[i][1]; // ERR  – independent of INT_STA
                rd_data[7:4] = ch_err_code_r[i];
              end
              CH_INT_STA_OFF:  rd_data = {30'b0, ch_int_sta_r[i]};
              CH_XFER_CNT_OFF: rd_data = {16'b0, xfer_cnt_i[i]};
              default: rd_valid = 1'b0;
            endcase
          end
        end
      end
    endcase
  end

  assign prdata_o  = rd_data;
  assign pslverr_o = psel_i & penable_i & ~rd_valid;

endmodule : dma_apb_csr

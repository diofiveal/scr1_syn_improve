/// Copyright (c) 2026. See LICENSE for details.
/// @file       <scr1_ras_exu_tb.sv>
/// @brief      EXU retirement tests for Return Address Stack training

`include "scr1_arch_description.svh"
`include "scr1_riscv_isa_decoding.svh"

module scr1_ras_exu_tb;

localparam logic [31:0] RET_TARGET = 32'h00001400;

bit clk, rst_n, req, stall, irq, debug_no_commit, breakpoint_req;
bit pred_vld, pred_taken, steered;
logic [31:0] predicted_target;
type_scr1_exu_cmd_s cmd;
logic ready, push, pop, redirect, irq_taken, exc_taken, init_pc;
logic [31:0] push_addr, pc, resume_pc;
`ifdef SCR1_MEM_STAGE_EN
bit mem_ready = 1'b1;
bit mem_done, mem_exc;
`endif

always #5 clk = ~clk;

scr1_pipe_exu i_dut (
    .rst_n                      (rst_n),
    .clk                        (clk),
    .idu2exu_req_i              (req),
    .exu2idu_rdy_o              (ready),
    .idu2exu_cmd_i              (cmd),
    .idu2exu_use_rs1_i          (1'b1),
    .idu2exu_use_rs2_i          (1'b0),
    .idu2exu_use_rd_i           (1'b1),
    .idu2exu_use_imm_i          (1'b1),
    .mprf2exu_rs1_data_i        (RET_TARGET),
    .mprf2exu_rs2_data_i        ('0),
    .csr2exu_r_data_i           ('0),
    .csr2exu_rw_exc_i           (1'b0),
    .exu2csr_take_irq_o         (irq_taken),
    .exu2csr_take_exc_o         (exc_taken),
    .csr2exu_new_pc_i           (32'h1c0),
    .csr2exu_irq_i              (irq),
    .csr2exu_ip_ie_i            (irq),
    .csr2exu_mstatus_mie_up_i   (stall),
    .dmem2exu_req_ack_i         (1'b0),
    .dmem2exu_rdata_i           ('0),
    .dmem2exu_resp_i            (SCR1_MEM_RESP_NOTRDY),
    .exu2pipe_init_pc_o         (init_pc),
    .hdu2exu_no_commit_i        (debug_no_commit),
    .hdu2exu_irq_dsbl_i         (1'b0),
    .hdu2exu_pc_advmt_dsbl_i    (1'b0),
    .hdu2exu_dmode_sstep_en_i   (1'b0),
    .hdu2exu_pbuf_fetch_i       (1'b0),
    .hdu2exu_dbg_halted_i       (1'b0),
    .hdu2exu_dbg_run2halt_i     (1'b0),
    .hdu2exu_dbg_halt2run_i     (1'b0),
    .hdu2exu_dbg_run_start_i    (1'b0),
    .hdu2exu_dbg_new_pc_i       ('0),
    .tdu2exu_ibrkpt_match_i     ('0),
    .tdu2exu_ibrkpt_exc_req_i   (breakpoint_req),
    .tdu2lsu_ibrkpt_exc_req_i   (1'b0),
    .tdu2lsu_dbrkpt_match_i     ('0),
    .tdu2lsu_dbrkpt_exc_req_i   (1'b0),
`ifdef SCR1_MEM_STAGE_EN
    .mem2exu_rdy_i              (mem_ready),
    .mem2exu_done_i             (mem_done),
    .mem2exu_ldata_i            ('0),
    .mem2exu_exc_i              (mem_exc),
    .mem2exu_exc_code_i         (SCR1_EXC_CODE_LD_ACCESS_FAULT),
    .mem2exu_rd_addr_i          ('0),
    .mem2exu_rd_w_req_i         (1'b0),
    .mem2exu_pc_i               ('0),
    .mem2exu_addr_i             ('0),
`endif
    .idu2exu_bpu_pred_i         (pred_taken),
    .idu2exu_bpu_vld_i          (pred_vld),
    .idu2exu_bpu_target_i       (predicted_target),
    .idu2exu_bpu_str_i          (steered),
    .idu2exu_bpu_steer_bypass_i (1'b0),
    .exu2ifu_bpu_ras_push_o     (push),
    .exu2ifu_bpu_ras_push_addr_o(push_addr),
    .exu2ifu_bpu_ras_is_return_o(pop),
    .exu2pipe_pc_curr_o         (pc),
    .exu2csr_pc_next_o          (resume_pc),
    .dmem_idle_i                (1'b1),
    .ifu2exu_imem_idle_i        (1'b1),
    .icache_invalidate_done_i   (1'b0),
    .exu2ifu_pc_new_req_o       (redirect)
);

task automatic issue(
    input bit is_call,
    input bit compressed,
    input bit predict,
    input logic [31:0] prediction
);
    cmd = '0;
    cmd.instr_rvc = compressed;
    cmd.jump_req = 1'b1;
    cmd.sum2_op = is_call ? SCR1_SUM2_OP_PC_IMM : SCR1_SUM2_OP_REG_IMM;
    cmd.rd_wb_sel = compressed && !is_call ? SCR1_RD_WB_NONE : SCR1_RD_WB_INC_PC;
    cmd.rd_addr = is_call ? 5'd1 : 5'd0;
    cmd.rs1_addr = is_call ? 5'd0 : 5'd1;
    cmd.imm = is_call ? 32'h40 : 32'd0;
    pred_vld = predict;
    pred_taken = predict;
    steered = predict;
    predicted_target = prediction;
    req = 1'b1;
    @(posedge clk);
    if (!ready) $fatal(1, "EXU test instruction was not accepted");
    @(negedge clk);
    req = 1'b0;
endtask

task automatic check_training(input bit expected_push, input bit expected_pop);
    #1;
    if (push !== expected_push || pop !== expected_pop || (push && pop)) begin
        $fatal(1, "Wrong training at %h: push=%b/%b pop=%b/%b",
               pc, push, expected_push, pop, expected_pop);
    end
    @(negedge clk);
endtask

initial begin
    cmd = '0;
    repeat (2) @(negedge clk);
    rst_n = 1'b1;
    @(posedge init_pc);
    @(negedge init_pc);
    @(negedge clk);

    issue(0, 0, 1, RET_TARGET);
    if (redirect !== 1'b0) $fatal(1, "Correctly steered RET redirected");
    check_training(0, 1);
    check_training(0, 0);

    issue(0, 0, 1, RET_TARGET + 4);
    if (redirect !== 1'b1) $fatal(1, "Incorrectly steered RET did not redirect");
    check_training(0, 1);
    issue(0, 1, 0, '0);
    check_training(0, 1);
    check_training(0, 0);

    issue(1, 1, 0, '0);
    stall = 1'b1;
    repeat (4) check_training(0, 0);
    stall = 1'b0;
    #1;
    if (push_addr !== pc+2) $fatal(1, "Wrong compressed link address");
    check_training(1, 0);
    check_training(0, 0);

    issue(1, 0, 0, '0);
    debug_no_commit = 1'b1;
    check_training(0, 0);
    debug_no_commit = 1'b0;
    check_training(0, 0);

    issue(0, 0, 0, '0);
    breakpoint_req = 1'b1;
    #1;
    if (exc_taken !== 1'b1) $fatal(1, "Instruction breakpoint did not reach EXU");
    check_training(0, 0);
    breakpoint_req = 1'b0;
    check_training(0, 0);

`ifdef SCR1_MEM_STAGE_EN
    issue(1, 0, 0, '0);
    mem_ready = 1'b0;
    repeat (3) check_training(0, 0);
    mem_ready = 1'b1;
    mem_done = 1'b1;
    mem_exc = 1'b1;
    #1;
    if (exc_taken !== 1'b1) $fatal(1, "Older MEM exception did not reach EXU");
    check_training(0, 0);
    mem_done = 1'b0;
    mem_exc = 1'b0;
    check_training(0, 0);
`endif

    issue(0, 0, 1, RET_TARGET);
    irq = 1'b1;
    #1;
`ifdef SCR1_MEM_STAGE_EN
    if (irq_taken !== 1'b0) $fatal(1, "IRQ interrupted a return before EXU drained");
    check_training(0, 1);
    if (irq_taken !== 1'b1) $fatal(1, "IRQ was lost after EXU drained");
    check_training(0, 0);
`else
    if (irq_taken !== 1'b1 || resume_pc !== RET_TARGET) begin
        $fatal(1, "IRQ did not save the resolved return target");
    end
    check_training(0, 1);
`endif
    irq = 1'b0;
    check_training(0, 0);

    $display("RTL12 RAS EXU training passed");
    $finish;
end

initial begin
    #5000;
    $fatal(1, "RAS EXU test timed out");
end

endmodule : scr1_ras_exu_tb

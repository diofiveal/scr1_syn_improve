/// Copyright (c) 2026. See LICENSE for details.
/// @file       <scr1_ras_monitor.svh>
/// @brief      System-level RAS scoreboard and counters

`ifdef SCR1_BPU_EN

`define SCR1_RAS_PIPE i_top.i_core_top.i_pipe_top
`define SCR1_RAS_EXU  `SCR1_RAS_PIPE.i_pipe_exu
`define SCR1_RAS_BPU  `SCR1_RAS_PIPE.i_pipe_ifu.i_pipe_bpu

localparam int unsigned RAS_TB_DEPTH = 8;

bit ras_check_en, ras_stats_en;
logic [31:0] ras_ref [0:RAS_TB_DEPTH-1];
int unsigned ras_ref_count;
int unsigned ras_cycles, ras_retired, ras_calls, ras_returns, ras_empty;
int unsigned ras_hits, ras_misses, ras_overflows, ras_miss_redirects, ras_redirects;
int unsigned ras_pred_ch1, ras_pred_ch2, ras_flush_full, ras_flush_live, ras_irq_live;
int unsigned ras_held_calls, ras_cancelled_calls, ras_correct_steers;

// A RAS prediction is a taken prediction for a return in EXU metadata.
// Fetch counters also include predictions which do not reach EXU.
initial begin
    ras_check_en = $test$plusargs("ras_check");
    ras_stats_en = $test$plusargs("ras_stats");
end

function automatic bit ras_cjr(input logic [15:0] instr);
    return instr == 16'h8082;
endfunction

function automatic bit ras_cmv_ra(input logic [15:0] instr);
    return (instr[15:7] == 9'b100000001) && (instr[1:0] == 2'b10) && (instr[6:2] != '0);
endfunction

task automatic ras_check_channel(
    input bit is_ret,
    input bit is_cmv,
    input logic vld,
    input logic pred_vld,
    input logic pred_taken,
    input logic [31:0] target
);
    if (vld && is_ret) begin
        if (pred_vld !== 1'b1 || pred_taken !== (ras_ref_count != 0)) begin
            $fatal(1, "RAS: wrong return prediction with %0d saved addresses", ras_ref_count);
        end
        if (pred_taken && target !== ras_ref[ras_ref_count-1]) begin
            $fatal(1, "RAS: target %h, expected %h", target, ras_ref[ras_ref_count-1]);
        end
    end
    if (vld && is_cmv && pred_taken) begin
        $fatal(1, "RAS: C.MV predicted as a return");
    end
endtask

always @(posedge clk) begin : ras_monitor
    bit run_checks, commit, call_insn, ret_insn, expected_push, expected_pop;
    bit push, pop, flush, predicted, wrong_target, redirected, ch1_ret, ch2_ret;
    logic [31:0] pc, ret_addr;
    if (!rst_n || rst_init || !test_running) begin
        ras_ref_count = 0;
        ras_cycles = 0;
        ras_retired = 0;
        ras_calls = 0;
        ras_returns = 0;
        ras_empty = 0;
        ras_hits = 0;
        ras_misses = 0;
        ras_overflows = 0;
        ras_miss_redirects = 0;
        ras_redirects = 0;
        ras_pred_ch1 = 0;
        ras_pred_ch2 = 0;
        ras_flush_full = 0;
        ras_flush_live = 0;
        ras_irq_live = 0;
        ras_held_calls = 0;
        ras_cancelled_calls = 0;
        ras_correct_steers = 0;
    end else if (ras_stats_en || (ras_check_en && (test_file == "ras.hex"))) begin
        run_checks = ras_check_en && (test_file == "ras.hex");
        pc = `SCR1_RAS_EXU.pc_curr_ff;
        ret_addr = pc + (`SCR1_RAS_EXU.exu_queue.instr_rvc ? 32'd2 : 32'd4);
        commit = `SCR1_RAS_EXU.exu_queue_vd && `SCR1_RAS_EXU.exu_rdy
              && !`SCR1_RAS_EXU.exu_exc_req && !`SCR1_RAS_EXU.init_pc;
`ifdef SCR1_MEM_STAGE_EN
        commit &= !`SCR1_RAS_EXU.mem_pending && !`SCR1_RAS_EXU.wb_vd_ff;
`endif
`ifdef SCR1_DBG_EN
        commit &= !`SCR1_RAS_EXU.hdu2exu_no_commit_i && !`SCR1_RAS_EXU.hdu2exu_dbg_halted_i
               && !`SCR1_RAS_EXU.hdu2exu_pc_advmt_dsbl_i;
`endif
        call_insn = `SCR1_RAS_EXU.exu_queue.jump_req
                 && (`SCR1_RAS_EXU.exu_queue.rd_wb_sel == SCR1_RD_WB_INC_PC)
                 && (`SCR1_RAS_EXU.exu_queue.rd_addr == 5'd1);
        ret_insn = `SCR1_RAS_EXU.exu_queue.jump_req
                && (`SCR1_RAS_EXU.exu_queue.sum2_op == SCR1_SUM2_OP_REG_IMM)
                && (`SCR1_RAS_EXU.exu_queue.rs1_addr == 5'd1)
                && (`SCR1_RAS_EXU.exu_queue.instr_rvc
                        ? (`SCR1_RAS_EXU.exu_queue.rd_wb_sel == SCR1_RD_WB_NONE)
                        : (`SCR1_RAS_EXU.exu_queue.rd_addr == 5'd0));
        expected_push = commit && call_insn;
        expected_pop = commit && ret_insn;
        push = `SCR1_RAS_BPU.bpu_train_push_i;
        pop = `SCR1_RAS_BPU.bpu_train_is_return_i;
        flush = `SCR1_RAS_BPU.bpu_flush_i;
        ch1_ret = ras_cjr(`SCR1_RAS_BPU.ch1_instr_i[15:0])
               || ((`SCR1_RAS_BPU.ch1_instr_i & 32'h000fffff) == 32'h00008067);
        ch2_ret = ras_cjr(`SCR1_RAS_BPU.ch2_instr_i[15:0]);
        if (run_checks) begin
            if (`SCR1_RAS_BPU.ras_cnt !== ras_ref_count[3:0] ||
                `SCR1_RAS_BPU.ras_vld !== (ras_ref_count != 0)) begin
                $fatal(1, "RAS: wrong count before EXU PC %h, actual %0d, expected %0d",
                       pc, `SCR1_RAS_BPU.ras_cnt, ras_ref_count);
            end
            if (ras_ref_count != 0 && `SCR1_RAS_BPU.ras_top !== ras_ref[ras_ref_count-1]) begin
                $fatal(1, "RAS: wrong top before EXU PC %h, actual %h, expected %h",
                       pc, `SCR1_RAS_BPU.ras_top, ras_ref[ras_ref_count-1]);
            end
            if (push !== expected_push || pop !== expected_pop || (push && pop)) begin
                $fatal(1, "RAS: EXU PC %h PUSH=%b/%b POP=%b/%b skip_redirect=%b",
                       pc, push, expected_push, pop, expected_pop, `SCR1_RAS_EXU.bpu_flush_skip);
            end
            if (push && `SCR1_RAS_BPU.bpu_train_push_addr_i !== ret_addr) begin
                $fatal(1, "RAS: wrong link address at EXU PC %h", pc);
            end
            ras_check_channel(ch1_ret, ras_cmv_ra(`SCR1_RAS_BPU.ch1_instr_i[15:0]),
                              `SCR1_RAS_BPU.ch1_vld_i, `SCR1_RAS_BPU.ch1_predvld_o,
                              `SCR1_RAS_BPU.ch1_pred_o, `SCR1_RAS_BPU.ch1_target_o);
            ras_check_channel(ch2_ret, ras_cmv_ra(`SCR1_RAS_BPU.ch2_instr_i[15:0]),
                              `SCR1_RAS_BPU.ch2_vld_i, `SCR1_RAS_BPU.ch2_predvld_o,
                              `SCR1_RAS_BPU.ch2_pred_o, `SCR1_RAS_BPU.ch2_target_o);
        end

        if (expected_pop) begin
            predicted = `SCR1_RAS_EXU.exu_bpu_vld_ff && `SCR1_RAS_EXU.exu_bpu_pred_ff;
            wrong_target = (`SCR1_RAS_EXU.exu_bpu_target_ff != `SCR1_RAS_EXU.jb_new_pc);
            redirected = `SCR1_RAS_EXU.exu2ifu_pc_new_req_o && !`SCR1_RAS_EXU.exu2csr_take_irq_o;
            ras_returns++;
            if (!`SCR1_RAS_BPU.ras_vld) ras_empty++;
            if (predicted && !wrong_target) ras_hits++;
            if (predicted && wrong_target) ras_misses++;
            if (predicted && wrong_target && redirected) ras_miss_redirects++;
            if (redirected) ras_redirects++;
            if (`SCR1_RAS_EXU.bpu_flush_skip) ras_correct_steers++;
        end
        if (expected_push) ras_calls++;
        if (`SCR1_RAS_BPU.ch1_pred_o && ch1_ret) ras_pred_ch1++;
        if (`SCR1_RAS_BPU.ch2_pred_o && ch2_ret) ras_pred_ch2++;
        if (`SCR1_RAS_EXU.exu2csr_take_irq_o && `SCR1_RAS_BPU.ras_vld) ras_irq_live++;
`ifdef SCR1_MEM_STAGE_EN
        if (`SCR1_RAS_EXU.exu_queue_vd && call_insn && `SCR1_RAS_EXU.mem_pending) ras_held_calls++;
        if (`SCR1_RAS_EXU.exu_queue_vd && call_insn && `SCR1_RAS_EXU.mem2exu_exc_i) ras_cancelled_calls++;
`endif

        if (flush) begin
            if (`SCR1_RAS_BPU.ras_vld) ras_flush_live++;
            if (`SCR1_RAS_BPU.ras_cnt == RAS_TB_DEPTH[3:0]) ras_flush_full++;
            ras_ref_count = 0;
        end else if (expected_push) begin
            if (`SCR1_RAS_BPU.ras_cnt == RAS_TB_DEPTH[3:0]) ras_overflows++;
            if (ras_ref_count == RAS_TB_DEPTH) begin
                for (int i = 0; i < RAS_TB_DEPTH-1; i++) ras_ref[i] = ras_ref[i+1];
                ras_ref[RAS_TB_DEPTH-1] = ret_addr;
            end else begin
                ras_ref[ras_ref_count] = ret_addr;
                ras_ref_count++;
            end
        end else if (expected_pop && ras_ref_count != 0) begin
            ras_ref_count--;
        end

        if (`SCR1_RAS_PIPE.curr_pc == SCR1_SIM_EXIT_ADDR) begin
            $display("RTL12 RAS %s cycles=%0d retired=%0d calls=%0d returns=%0d predicted=%0d hit=%0d miss=%0d empty=%0d overflow=%0d wrong_redirect=%0d ret_redirect=%0d ch1=%0d ch2=%0d flush_live=%0d flush_full=%0d irq_live=%0d held=%0d cancelled=%0d steered_hit=%0d",
                     test_file, ras_cycles, ras_retired, ras_calls, ras_returns, ras_hits + ras_misses,
                     ras_hits, ras_misses, ras_empty, ras_overflows, ras_miss_redirects, ras_redirects,
                     ras_pred_ch1, ras_pred_ch2, ras_flush_live, ras_flush_full, ras_irq_live,
                     ras_held_calls, ras_cancelled_calls, ras_correct_steers);
            if (run_checks) begin
                if (!ras_calls || !ras_returns || !ras_correct_steers || !ras_misses || !ras_empty || !ras_overflows ||
                    !ras_pred_ch1 || !ras_pred_ch2 || !ras_flush_live || !ras_irq_live ||
                    ras_ref_count != 0) begin
                    $fatal(1, "RAS: missing directed coverage or nonempty stack at exit");
                end
                $display("RTL12 RAS system scoreboard passed");
            end
        end

        ras_cycles++;
`ifndef SCR1_CSR_REDUCED_CNT
        if (`SCR1_RAS_PIPE.instret_nexc) ras_retired++;
`else
        if (`SCR1_RAS_PIPE.instret && !`SCR1_RAS_EXU.exu_exc_req) ras_retired++;
`endif
    end
end

`undef SCR1_RAS_BPU
`undef SCR1_RAS_EXU
`undef SCR1_RAS_PIPE

`endif // SCR1_BPU_EN

/// Copyright (c) 2026. See LICENSE for details.
/// @file       <scr1_ras_tb.sv>
/// @brief      Standalone Return Address Stack testbench

`include "scr1_arch_description.svh"

module scr1_ras_tb;

timeunit 1ns;
timeprecision 1ps;

localparam int unsigned RAS_DEPTH = 8;
localparam logic [31:0] RET  = 32'h00008067; // JALR x0, x1, 0
localparam logic [31:0] CRET = 32'h00008082; // C.JR x1
localparam logic [31:0] CMV  = 32'h0000808a; // C.MV x1, x2

bit clk;
bit rst_n;
bit flush;
bit push;
bit pop;
bit fetch1, fetch2;
logic [31:0] push_addr;
logic [31:0] instr1, instr2;
logic pred1, pred2;
logic vld1, vld2;
logic [31:0] target1, target2;

logic [31:0] entries [0:RAS_DEPTH-1];
int unsigned count;
int unsigned expected_ptr;
logic [31:0] random_state = 32'h521e3b19;

always #5 clk = ~clk;

scr1_pipe_bpu i_dut (
    .clk                    (clk),
    .rst_n                  (rst_n),
    .ch1_pc_i               (32'h100),
    .ch1_instr_i            (instr1),
    .ch1_vld_i              (fetch1),
    .ch1_pred_o             (pred1),
    .ch1_target_o           (target1),
    .ch1_predvld_o          (vld1),
    .ch2_pc_i               (32'h102),
    .ch2_instr_i            (instr2),
    .ch2_vld_i              (fetch2),
    .ch2_pred_o             (pred2),
    .ch2_target_o           (target2),
    .ch2_predvld_o          (vld2),
`ifdef SCR1_BPU_FTB_EN
    .ftb_idx_pc_i           ('0),
    .ftb_hit_o              (),
    .ftb_target_o           (),
`endif
    .bpu_flush_i            (flush),
    .bpu_train_vld_i        (1'b0),
    .bpu_train_pc_i         ('0),
    .bpu_train_taken_i      (1'b0),
    .bpu_train_target_i     ('0),
    .bpu_train_push_i       (push),
    .bpu_train_push_addr_i  (push_addr),
    .bpu_train_is_return_i  (pop)
);

task automatic check_stack;
    bit has_top;
    has_top = (count != 0);
    if (i_dut.ras_cnt !== count[3:0] || i_dut.ras_vld !== has_top) begin
        $fatal(1, "Wrong RAS occupancy: actual=%0d expected=%0d", i_dut.ras_cnt, count);
    end
    if (int'(i_dut.ras_wr_ptr) !== expected_ptr) begin
        $fatal(1, "Wrong RAS pointer: actual=%0d expected=%0d", i_dut.ras_wr_ptr, expected_ptr);
    end
    if (has_top && i_dut.ras_top !== entries[count-1]) begin
        $fatal(1, "Wrong RAS top: actual=%h expected=%h", i_dut.ras_top, entries[count-1]);
    end
    if (vld1 !== (fetch1 && (instr1 != CMV)) ||
        vld2 !== (fetch2 && (instr2 != CMV)) ||
        pred1 !== (fetch1 && (instr1 != CMV) && has_top) ||
        pred2 !== (fetch2 && (instr2 != CMV) && has_top)) begin
        $fatal(1, "Wrong return prediction valid/taken on either channel");
    end
    if (has_top && ((pred1 && target1 !== entries[count-1]) ||
                    (pred2 && target2 !== entries[count-1]))) begin
        $fatal(1, "Wrong RAS target on either prediction channel");
    end
endtask

task automatic step(input bit do_push, input bit do_pop, input bit do_flush,
                    input logic [31:0] addr);
    @(negedge clk);
    push = do_push;
    pop = do_pop;
    flush = do_flush;
    push_addr = addr;
    @(posedge clk);
    if (do_flush) begin
        count = 0;
        expected_ptr = 0;
    end else if (do_push) begin
        expected_ptr = (expected_ptr + 1) % RAS_DEPTH;
        if (count == RAS_DEPTH) begin
            for (int i = 0; i < RAS_DEPTH-1; i++) entries[i] = entries[i+1];
            entries[RAS_DEPTH-1] = addr;
        end else begin
            entries[count] = addr;
            count++;
        end
    end else if (do_pop && count != 0) begin
        count--;
        expected_ptr = (expected_ptr + RAS_DEPTH - 1) % RAS_DEPTH;
    end
    #1;
    check_stack();
endtask

initial begin
    fetch1 = 1'b1;
    fetch2 = 1'b1;
    instr1 = RET;
    instr2 = CRET;
    repeat (2) @(negedge clk);
    check_stack();
    rst_n = 1'b1;

    step(0, 1, 0, '0);
    step(1, 0, 0, 32'h102);
    step(0, 1, 0, '0);
    for (int i = 1; i <= 16; i++) step(1, 0, 0, 32'h200 + 2*i);
    repeat (8) step(0, 1, 0, '0);
    step(0, 1, 0, '0);

    repeat (8) step(1, 0, 0, 32'h300);
    step(0, 0, 1, '0);
    step(1, 0, 1, 32'h400);
    step(1, 0, 0, 32'h502);
    step(1, 0, 0, 32'h600);
    step(0, 1, 0, '0);
    step(1, 0, 0, 32'h702);
    instr1 = CRET;
    step(0, 0, 0, '0);
    instr1 = CMV;
    instr2 = CMV;
    step(0, 0, 0, '0);
    instr1 = RET;
    instr2 = CRET;
    step(0, 1, 1, '0);

    for (int i = 0; i < 2000; i++) begin
        random_state = (random_state ^ (random_state << 13));
        random_state = (random_state ^ (random_state >> 17));
        random_state = (random_state ^ (random_state << 5));
        fetch1 = random_state[6];
        fetch2 = random_state[7];
        step(random_state[3:0] < 9, random_state[3:0] >= 11,
             random_state[8:4] == 0, {random_state[31:1], 1'b0});
    end

    @(negedge clk);
    rst_n = 1'b0;
    expected_ptr = 0;
    count = 0;
    #1;
    check_stack();
    $display("RTL12 RAS standalone passed");
    $finish;
end

endmodule : scr1_ras_tb

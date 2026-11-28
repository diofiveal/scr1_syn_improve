`timescale 1ns/1ps
`include "scr1_memif.svh"

module scr1_write_error_tb;
    logic clk = 1'b0;
    always #5 clk = ~clk;

    logic rst_n, req, req_ack, posted;
    type_scr1_mem_cmd_e cmd;
    logic [31:0] addr, data;
    type_scr1_mem_resp_e resp, mem_resp;
    logic mem_req, mem_ack;
    logic [31:0] mem_addr, mem_data;
    type_scr1_mem_width_e width, mem_width;
    logic idle, full, fault_event, fault_valid, fault_ack;
    logic inv_req, inv_done;
    logic [31:0] fault_addr, fault_data, inv_addr;
    type_scr1_mem_width_e fault_width;

    logic diag_req, diag_irq, diag_accept;
    type_scr1_mem_cmd_e diag_cmd;
    logic [4:0] diag_offset;
    logic [31:0] diag_data;
    type_scr1_mem_resp_e diag_resp;

    scr1_write_buffer i_wb (
        .clk(clk), .rst_n(rst_n),
        .dcache_req_i(req), .dcache_cmd_i(cmd), .dcache_width_i(width),
        .dcache_addr_i(addr), .dcache_wdata_i(data), .dcache_burst_len_i(8'd0),
        .dcache_posted_i(posted), .dcache_req_ack_o(req_ack),
        .dcache_rvalid_o(), .dcache_rlast_o(), .dcache_rdata_o(), .dcache_resp_o(resp),
        .memory_req_o(mem_req), .memory_cmd_o(), .memory_width_o(mem_width),
        .memory_addr_o(mem_addr), .memory_wdata_o(mem_data), .memory_burst_len_o(),
        .memory_req_ack_i(mem_ack), .memory_rvalid_i(1'b0), .memory_rlast_i(1'b0),
        .memory_rdata_i(32'd0), .memory_resp_i(mem_resp),
        .wb_fault_event_o(fault_event), .wb_fault_valid_o(fault_valid),
        .wb_fault_addr_o(fault_addr), .wb_fault_data_o(fault_data),
        .wb_fault_width_o(fault_width), .wb_fault_ack_i(fault_ack && diag_accept),
        .error_inv_req_o(inv_req), .error_inv_addr_o(inv_addr), .error_inv_done_i(inv_done),
        .buffer_idle_o(idle), .buffer_full_o(full), .buffer_empty_o(), .buffer_count_o(),
        .write_error_o(), .perf_enqueue_o(), .perf_dequeue_o(), .perf_full_stall_o()
    );

    scr1_mem_error_handler i_diag (
        .clk(clk), .rst_n(rst_n), .req_i(diag_req), .cmd_i(diag_cmd),
        .width_i(SCR1_MEM_WIDTH_WORD), .offset_i(diag_offset), .wdata_i(32'd1),
        .req_ack_o(), .rdata_o(diag_data), .resp_o(diag_resp),
        .fault_valid_i(fault_valid && diag_accept), .fault_addr_i(fault_addr),
        .fault_data_i(fault_data), .fault_width_i(fault_width), .fault_ack_o(fault_ack),
        .recovery_busy_i(inv_req), .mem_error_irq_o(diag_irq)
    );

    task automatic enqueue(input int index);
        req   = 1'b1;
        addr  = 32'h8000 + 4*index;
        data  = 32'ha000 + index;
        width = (index == 0) ? SCR1_MEM_WIDTH_HWORD : SCR1_MEM_WIDTH_WORD;
        #1;
        if (!req_ack) $fatal(1, "Store did not enqueue");
        @(negedge clk);
        if (resp != SCR1_MEM_RESP_RDY_OK) $fatal(1, "Posted response was delayed");
        req = 1'b0;
    endtask

    task automatic read_diag(input logic [4:0] offset, input logic [31:0] expected);
        diag_req    = 1'b1;
        diag_cmd    = SCR1_MEM_CMD_RD;
        diag_offset = offset;
        @(negedge clk);
        if ((diag_resp != SCR1_MEM_RESP_RDY_OK) || (diag_data !== expected)) begin
            $fatal(1, "Read %h returned %h, expected %h", offset, diag_data, expected);
        end
        diag_req = 1'b0;
    endtask

    initial begin
        rst_n       = 1'b0;
        req         = 1'b0;
        cmd         = SCR1_MEM_CMD_WR;
        width       = SCR1_MEM_WIDTH_WORD;
        addr        = '0;
        data        = '0;
        posted      = 1'b1;
        mem_ack     = 1'b0;
        mem_resp    = SCR1_MEM_RESP_NOTRDY;
        inv_done    = 1'b0;
        diag_req    = 1'b0;
        diag_cmd    = SCR1_MEM_CMD_RD;
        diag_offset = '0;
        diag_accept = 1'b0;
        repeat (2) @(negedge clk);
        rst_n = 1'b1;

        for (int index = 0; index < 4; index++) enqueue(index);
        #1;
        if (!full) $fatal(1, "FIFO did not fill");

        // Return ACK and error together, while enqueueing to the full FIFO.
        mem_ack  = 1'b1;
        mem_resp = SCR1_MEM_RESP_RDY_ER;
        #1;
        if (!fault_event || (mem_addr != 32'h8000) || (mem_data != 32'ha000)
            || (mem_width != SCR1_MEM_WIDTH_HWORD)) $fatal(1, "Incorrect bus head");
        enqueue(4);
        mem_ack  = 1'b0;
        mem_resp = SCR1_MEM_RESP_NOTRDY;
        repeat (2) @(negedge clk);
        if (!fault_valid || mem_req || (fault_addr != 32'h8000)
            || (fault_data != 32'ha000) || (fault_width != SCR1_MEM_WIDTH_HWORD)) begin
            $fatal(1, "Fault metadata changed before acknowledgement");
        end
        diag_accept = 1'b1;
        @(negedge clk);
        if (!diag_irq) $fatal(1, "First fault did not raise IRQ");
        read_diag(5'h00, 32'd9);
        read_diag(5'h0c, 32'd5);
        read_diag(5'h04, 32'h8000);

        for (int index = 1; index <= 4; index++) begin
            #1;
            if (!mem_req || (mem_addr != (32'h8000 + 4*index))
                || (mem_data != (32'ha000 + index))) $fatal(1, "Lost or reordered store");
            mem_ack = 1'b1;
            @(negedge clk);
            mem_ack = 1'b0;
            repeat (2) @(negedge clk);
            if (mem_req) $fatal(1, "Resent an accepted store");
            mem_resp = SCR1_MEM_RESP_RDY_ER;
            @(negedge clk);
            mem_resp = SCR1_MEM_RESP_NOTRDY;
            if (index == 1) begin
                // The handler sees fault_valid on the same edge as CLEAR.
                diag_req    = 1'b1;
                diag_cmd    = SCR1_MEM_CMD_WR;
                diag_offset = 5'h14;
            end
            @(negedge clk);
            diag_req = 1'b0;
        end

        if (!idle || !diag_irq) $fatal(1, "Drain should finish with diagnostic IRQ pending");
        read_diag(5'h00, 32'd11);
        read_diag(5'h04, 32'h8004);
        read_diag(5'h08, 32'ha001);
        read_diag(5'h10, 32'd4);

        // Every failed address survives, including the one issued on full pop.
        for (int index = 0; index <= 4; index++) begin
            if (!inv_req || (inv_addr != (32'h8000 + 4*index))) $fatal(1, "Lost invalidation address");
            inv_done = 1'b1;
            @(negedge clk);
        end
        inv_done = 1'b0;
        if (inv_req) $fatal(1, "Unexpected duplicate invalidation");

        diag_req    = 1'b1;
        diag_cmd    = SCR1_MEM_CMD_WR;
        diag_offset = 5'h14;
        @(negedge clk);
        diag_req = 1'b0;
        if (diag_irq) $fatal(1, "Clear did not drop IRQ");

        posted   = 1'b0;
        req      = 1'b1;
        mem_ack  = 1'b1;
        mem_resp = SCR1_MEM_RESP_RDY_ER;
        addr     = 32'h18000;
        @(negedge clk);
        if ((resp != SCR1_MEM_RESP_RDY_ER) || fault_valid || inv_req || diag_irq) begin
            $fatal(1, "Pass-through write error was misrouted");
        end
        $display("RTL03 WB/diagnostic tests passed");
        $finish;
    end
endmodule : scr1_write_error_tb

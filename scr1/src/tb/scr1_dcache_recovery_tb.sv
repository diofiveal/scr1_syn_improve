`timescale 1ns/1ps
`include "scr1_memif.svh"

module scr1_dcache_recovery_tb;
    localparam logic [31:0] ADDR_A = 32'h20;
    localparam logic [31:0] ADDR_B = 32'h60;

    logic clk = 1'b0;
    always #5 clk = ~clk;

    logic rst_n, req, ack, idle, recovery_busy;
    type_scr1_mem_cmd_e cmd;
    type_scr1_mem_resp_e resp, mem_resp;
    logic [31:0] addr, data, rdata, mem_addr;
    logic mem_req, mem_ack;
    type_scr1_mem_cmd_e mem_cmd;
    logic read_pending, write_pending, fail_write;
    logic [31:0] read_addr;
    int read_count;

    function automatic logic [31:0] initial_word(input logic [31:0] byte_addr);
        return 32'h12340000 | byte_addr;
    endfunction

    scr1_dcache #(
        .DCACHE_SIZE_BYTES(64), .DCACHE_LINE_BYTES(16),
        .DCACHE_AXI_BURST_ENABLE(1'b0)
    ) i_dut (
        .clk(clk), .rst_n(rst_n),
        .router_req_i(req), .router_cmd_i(cmd), .router_width_i(SCR1_MEM_WIDTH_WORD),
        .router_addr_i(addr), .router_wdata_i(data), .router_req_ack_o(ack),
        .router_rdata_o(rdata), .router_resp_o(resp), .dcache_idle_o(idle),
        .recovery_busy_o(recovery_busy), .wb_fault_ack_i(1'b1),
        .wb_fault_valid_o(), .wb_fault_addr_o(), .wb_fault_data_o(), .wb_fault_width_o(),
        .memory_req_o(mem_req), .memory_cmd_o(mem_cmd), .memory_width_o(),
        .memory_addr_o(mem_addr), .memory_wdata_o(), .memory_burst_len_o(),
        .memory_req_ack_i(mem_ack), .memory_rvalid_i(read_pending), .memory_rlast_i(read_pending),
        .memory_rdata_i(initial_word(read_addr)), .memory_resp_i(mem_resp)
    );

    assign mem_ack = !read_pending && !write_pending;
    assign mem_resp = read_pending ? SCR1_MEM_RESP_RDY_OK
                    : (write_pending && fail_write) ? SCR1_MEM_RESP_RDY_ER
                    : SCR1_MEM_RESP_NOTRDY;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            read_pending  <= 1'b0;
            write_pending <= 1'b0;
            read_addr     <= '0;
            read_count    <= 0;
        end else begin
            read_pending <= mem_req && mem_ack && (mem_cmd == SCR1_MEM_CMD_RD);
            if (mem_req && mem_ack) begin
                if (mem_cmd == SCR1_MEM_CMD_RD) begin
                    read_addr  <= mem_addr;
                    read_count <= read_count + 1;
                end else begin
                    write_pending <= 1'b1;
                end
            end else if (fail_write) begin
                write_pending <= 1'b0;
            end
        end
    end

    task automatic start_request(input type_scr1_mem_cmd_e c, input logic [31:0] a);
        req  = 1'b1;
        cmd  = c;
        addr = a;
        do @(posedge clk); while (!ack);
        @(negedge clk);
        req = 1'b0;
    endtask

    task automatic receive(input logic [31:0] expected);
        type_scr1_mem_cmd_e saved_cmd;
        saved_cmd = cmd;
        do @(posedge clk); while (resp == SCR1_MEM_RESP_NOTRDY);
        if (resp !== SCR1_MEM_RESP_RDY_OK) $fatal(1, "Wrong response to %h", addr);
        if ((saved_cmd == SCR1_MEM_CMD_RD) && (rdata !== expected)) begin
            $fatal(1, "Load at %h returned %h, expected %h", addr, rdata, expected);
        end
        @(negedge clk);
    endtask

    task automatic load_word(input logic [31:0] a);
        start_request(SCR1_MEM_CMD_RD, a);
        receive(initial_word(a));
    endtask

    task automatic start_posted_store;
        start_request(SCR1_MEM_CMD_WR, ADDR_A);
        receive('0);
        while (!write_pending) @(negedge clk);
    endtask

    task automatic complete_error;
        fail_write = 1'b1;
        #1;
        if (idle || !recovery_busy || (resp !== SCR1_MEM_RESP_NOTRDY)) begin
            $fatal(1, "Old load escaped in the write-error cycle");
        end
        @(negedge clk);
        fail_write = 1'b0;
    endtask

    initial begin
        int reads_before;
        rst_n = 1'b0;
        req = 1'b0;
        cmd = SCR1_MEM_CMD_RD;
        addr = '0;
        data = 32'hdeadcafe;
        fail_write = 1'b0;
        repeat (2) @(negedge clk);
        rst_n = 1'b1;

        // A local hit was about to see the speculative value.
        load_word(ADDR_A);
        start_posted_store();
        start_request(SCR1_MEM_CMD_RD, ADDR_A);
        complete_error();
        receive(initial_word(ADDR_A));

        // A and B share an index but have different tags. With victim enabled,
        // promote B and move the speculative A to the victim during its fault.
        load_word(ADDR_B);
        load_word(ADDR_A);
        start_posted_store();
        start_request(SCR1_MEM_CMD_RD, ADDR_B);
`ifdef SCR1_DCACHE_VICTIM_EN
        while (!i_dut.cache_refill_we) @(negedge clk);
`else
        while (!i_dut.ctrl_memory_req) @(negedge clk);
`endif
        reads_before = read_count;
        complete_error();
        receive(initial_word(ADDR_B));
`ifdef SCR1_DCACHE_VICTIM_EN
        if (read_count != reads_before) $fatal(1, "Recovery discarded an unrelated cache line");
`endif
        load_word(ADDR_B);
        reads_before = read_count;
        load_word(ADDR_A);
        if (read_count == reads_before) $fatal(1, "Faulted line survived in cache");
        if (!idle || recovery_busy) $fatal(1, "Recovery did not release DMEM");

        $display("RTL03 D-cache recovery tests passed");
        $finish;
    end

    initial begin
        #10000;
        $fatal(1, "D-cache recovery test timed out");
    end
endmodule : scr1_dcache_recovery_tb


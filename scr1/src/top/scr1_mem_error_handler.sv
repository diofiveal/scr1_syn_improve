`include "scr1_memif.svh"

module scr1_mem_error_handler (
    input  logic                         clk,
    input  logic                         rst_n,

    input  logic                         req_i,
    input  type_scr1_mem_cmd_e           cmd_i,
    input  type_scr1_mem_width_e         width_i,
    input  logic [4:0]                   offset_i,
    input  logic [`SCR1_DMEM_DWIDTH-1:0] wdata_i,
    output logic                         req_ack_o,
    output logic [`SCR1_DMEM_DWIDTH-1:0] rdata_o,
    output type_scr1_mem_resp_e          resp_o,

    input  logic                         fault_valid_i,
    input  logic [`SCR1_DMEM_AWIDTH-1:0] fault_addr_i,
    input  logic [`SCR1_DMEM_DWIDTH-1:0] fault_data_i,
    input  type_scr1_mem_width_e         fault_width_i,
    output logic                         fault_ack_o,
    input  logic                         recovery_busy_i,
    output logic                         mem_error_irq_o
);

    localparam logic [4:0] MEM_ERR_STATUS = 5'h00;
    localparam logic [4:0] MEM_ERR_ADDR   = 5'h04;
    localparam logic [4:0] MEM_ERR_DATA   = 5'h08;
    localparam logic [4:0] MEM_ERR_INFO   = 5'h0C;
    localparam logic [4:0] MEM_ERR_COUNT  = 5'h10;
    localparam logic [4:0] MEM_ERR_CLEAR  = 5'h14;

    logic                         pending_q, multiple_q, overflow_q;
    logic [`SCR1_DMEM_AWIDTH-1:0] addr_q;
    logic [`SCR1_DMEM_DWIDTH-1:0] data_q, count_q;
    type_scr1_mem_width_e         width_q;
    logic                         clear_req;
    type_scr1_mem_resp_e          resp;
    logic [`SCR1_DMEM_DWIDTH-1:0] rdata;

    assign req_ack_o       = 1'b1;
    assign fault_ack_o     = 1'b1;
    assign mem_error_irq_o = pending_q;
    assign clear_req = req_i && (cmd_i == SCR1_MEM_CMD_WR)
                     && (width_i == SCR1_MEM_WIDTH_WORD)
                     && (offset_i == MEM_ERR_CLEAR) && wdata_i[0];

    always_comb begin
        rdata = '0;
        resp  = SCR1_MEM_RESP_NOTRDY;
        if (req_i) begin
            resp = SCR1_MEM_RESP_RDY_ER;
            if (width_i == SCR1_MEM_WIDTH_WORD) begin
                if (cmd_i == SCR1_MEM_CMD_RD) begin
                    resp = SCR1_MEM_RESP_RDY_OK;
                    case (offset_i)
                        MEM_ERR_STATUS: rdata[3:0] = {recovery_busy_i, overflow_q, multiple_q, pending_q};
                        MEM_ERR_ADDR:   rdata = addr_q;
                        MEM_ERR_DATA:   rdata = data_q;
                        MEM_ERR_INFO:   rdata[2:0] = {pending_q, width_q};
                        MEM_ERR_COUNT:  rdata = count_q;
                        MEM_ERR_CLEAR:  begin end
                        default:        resp = SCR1_MEM_RESP_RDY_ER;
                    endcase
                end else if ((cmd_i == SCR1_MEM_CMD_WR) && (offset_i == MEM_ERR_CLEAR)) begin
                    resp = SCR1_MEM_RESP_RDY_OK;
                end
            end
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            resp_o     <= SCR1_MEM_RESP_NOTRDY;
            rdata_o    <= '0;
            pending_q  <= 1'b0;
            multiple_q <= 1'b0;
            overflow_q <= 1'b0;
            addr_q     <= '0;
            data_q     <= '0;
            width_q    <= SCR1_MEM_WIDTH_BYTE;
            count_q    <= '0;
        end else begin
            resp_o  <= resp;
            rdata_o <= rdata;
            if (fault_valid_i) begin
                pending_q <= 1'b1;
                if (clear_req || !pending_q) begin
                    // New fault wins a simultaneous software clear.
                    addr_q     <= fault_addr_i;
                    data_q     <= fault_data_i;
                    width_q    <= fault_width_i;
                    count_q    <= 1;
                    multiple_q <= 1'b0;
                    overflow_q <= 1'b0;
                end else begin
                    multiple_q <= 1'b1;
                    if (&count_q) begin
                        overflow_q <= 1'b1;
                    end else begin
                        count_q <= count_q + 1'b1;
                    end
                end
            end else if (clear_req) begin
                pending_q  <= 1'b0;
                multiple_q <= 1'b0;
                overflow_q <= 1'b0;
                addr_q     <= '0;
                data_q     <= '0;
                width_q    <= SCR1_MEM_WIDTH_BYTE;
                count_q    <= '0;
            end
        end
    end

endmodule : scr1_mem_error_handler

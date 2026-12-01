// async_fifo.sv - dual-clock FIFO with Gray-coded pointers (Cummings style).
//
// * Depth = 2**AW entries, DW bits each.
// * Read side is first-word-fall-through: rdata is valid whenever !rempty,
//   rd_en pops it. no_rw_check: Gray pointers never collide on the same
//   address (Quartus dual-clock RAM RdW is otherwise undefined).
// * wlevel is the occupancy as seen from the write clock domain. It is
//   pessimistic (the read pointer arrives 2 wclk late), so it is safe to use
//   for "is there room for a burst" decisions.
// Original code, no third-party source copied.
module async_fifo #(
    parameter int DW = 64,
    parameter int AW = 5          // depth = 32
) (
    // write domain
    input  logic          wclk,
    input  logic          wrst,
    input  logic          wr_en,
    input  logic [DW-1:0] wdata,
    output logic          wfull,
    output logic [AW:0]   wlevel,
    // read domain
    input  logic          rclk,
    input  logic          rrst,
    input  logic          rd_en,
    output logic [DW-1:0] rdata,
    output logic          rempty
);
    (* ramstyle = "no_rw_check" *) logic [DW-1:0] mem [0:(1<<AW)-1];

    // ---------------- write domain ----------------
    logic [AW:0] wbin, wgray, rq1_gray, rq2_gray;
    logic [AW:0] wbin_n, wgray_n, rq2_bin;

    assign wbin_n  = wbin + {{AW{1'b0}}, (wr_en & ~wfull)};
    assign wgray_n = (wbin_n >> 1) ^ wbin_n;

    always_ff @(posedge wclk) begin
        if (wr_en && !wfull) mem[wbin[AW-1:0]] <= wdata;
        if (wrst) begin
            wbin <= '0; wgray <= '0; wfull <= 1'b0;
            rq1_gray <= '0; rq2_gray <= '0;
        end else begin
            wbin  <= wbin_n;
            wgray <= wgray_n;
            // full: next write gray == read gray with the two MSBs inverted
            wfull <= (wgray_n == {~rq2_gray[AW:AW-1], rq2_gray[AW-2:0]});
            {rq2_gray, rq1_gray} <= {rq1_gray, rgray};   // 2-FF synchroniser
        end
    end

    // gray -> binary for the occupancy count
    always_comb begin
        rq2_bin[AW] = rq2_gray[AW];
        for (int i = AW-1; i >= 0; i--) rq2_bin[i] = rq2_bin[i+1] ^ rq2_gray[i];
    end
    assign wlevel = wbin - rq2_bin;

    // ---------------- read domain ----------------
    logic [AW:0] rbin, rgray, wq1_gray, wq2_gray;
    logic [AW:0] rbin_n, rgray_n;

    assign rbin_n  = rbin + {{AW{1'b0}}, (rd_en & ~rempty)};
    assign rgray_n = (rbin_n >> 1) ^ rbin_n;
    assign rdata   = mem[rbin[AW-1:0]];

    always_ff @(posedge rclk) begin
        if (rrst) begin
            rbin <= '0; rgray <= '0; rempty <= 1'b1;
            wq1_gray <= '0; wq2_gray <= '0;
        end else begin
            rbin   <= rbin_n;
            rgray  <= rgray_n;
            rempty <= (rgray_n == wq2_gray);
            {wq2_gray, wq1_gray} <= {wq1_gray, wgray};   // 2-FF synchroniser
        end
    end
endmodule

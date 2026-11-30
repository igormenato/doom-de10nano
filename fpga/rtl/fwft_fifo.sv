// Single-clock first-word-fall-through FIFO on an inferred block RAM.
// 'level' counts every word written and not yet popped (including the ones
// still in the RAM read pipeline), so it is safe for flow control.
module fwft_fifo #(parameter W = 128, parameter AW = 9)(
  input  logic          clk,
  input  logic          flush,     // synchronous clear
  input  logic          wr,
  input  logic [W-1:0]  wdata,
  input  logic          rd,        // pop head; only honoured when valid
  output logic [W-1:0]  dout,
  output logic          valid,
  output logic [AW:0]   level
);
  (* ramstyle = "M10K, no_rw_check" *) logic [W-1:0] mem [0:(1<<AW)-1];
  logic [AW-1:0] wptr, rptr;
  logic [AW:0]   visible;          // words the read port can see
  logic          wr_d1, wr_d2;
  logic          pop;

  assign pop   = rd && valid;
  assign valid = (visible != 0);

  // RAM write
  always_ff @(posedge clk) if (wr) mem[wptr] <= wdata;

  // RAM read: q always shows mem[rptr]; read address runs one ahead on pop.
  wire [AW-1:0] raddr = pop ? rptr + 1'b1 : rptr;
  always_ff @(posedge clk) dout <= mem[raddr];

  always_ff @(posedge clk) begin
    if (flush) begin
      wptr <= '0; rptr <= '0; level <= '0; visible <= '0;
      wr_d1 <= 1'b0; wr_d2 <= 1'b0;
    end else begin
      if (wr) wptr <= wptr + 1'b1;
      if (pop) rptr <= rptr + 1'b1;
      level <= level + (wr ? 1'b1 : 1'b0) - (pop ? 1'b1 : 1'b0);
      // a word written at t is in the RAM at t+1 and on dout at t+2
      wr_d1 <= wr; wr_d2 <= wr_d1;
      visible <= visible + (wr_d2 ? 1'b1 : 1'b0) - (pop ? 1'b1 : 1'b0);
    end
  end
endmodule

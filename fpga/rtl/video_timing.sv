// 640x480@60 (VESA DMT / CEA-861 VIC 1) timing generator. Negative syncs.
module video_timing #(
  parameter H_ACT = 640, H_FP = 16, H_SYNC = 96, H_BP = 48,
  parameter V_ACT = 480, V_FP = 10, V_SYNC = 2,  V_BP = 33
)(
  input  logic        clk,
  input  logic        rst,
  output logic [10:0] x,
  output logic [10:0] y,
  output logic        de,
  output logic        hs_n,
  output logic        vs_n,
  output logic        vblank_start   // 1-cycle pulse at (x=0, y=V_ACT)
);
  localparam H_TOT = H_ACT + H_FP + H_SYNC + H_BP;  // 800
  localparam V_TOT = V_ACT + V_FP + V_SYNC + V_BP;  // 525

  always_ff @(posedge clk) begin
    if (rst) begin
      x <= '0; y <= '0;
    end else if (x == H_TOT - 1) begin
      x <= '0;
      y <= (y == V_TOT - 1) ? '0 : y + 1'b1;
    end else begin
      x <= x + 1'b1;
    end
  end

  assign de   = (x < H_ACT) && (y < V_ACT);
  assign hs_n = ~((x >= H_ACT + H_FP) && (x < H_ACT + H_FP + H_SYNC));
  assign vs_n = ~((y >= V_ACT + V_FP) && (y < V_ACT + V_FP + V_SYNC));
  assign vblank_start = (x == 0) && (y == V_ACT);
endmodule

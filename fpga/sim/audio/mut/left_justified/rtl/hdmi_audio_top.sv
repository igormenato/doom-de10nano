// hdmi_audio_top.sv - HPS DDR ring buffer -> ADV7513 I2S.
// Two clock domains:
//   clk_bus   (e.g. 100 MHz): CSR slave on the LW HPS-to-FPGA bridge,
//                             Avalon-MM read master on an f2sdram port
//   clk_audio (24.576 MHz from an audio PLL): I2S timing, also MCLK.
// Crossings: async_fifo (data), 2-FF sync (EN), toggle sync (underrun event).
module hdmi_audio_top #(
    parameter int MAX_BURST = 8,
    parameter int FIFO_AW   = 5
) (
    input  logic        clk_bus,
    input  logic        rst_bus,
    input  logic        clk_audio,
    input  logic        rst_audio,
    // CSR (lightweight bridge)
    input  logic [2:0]  avs_address,
    input  logic        avs_read,
    input  logic        avs_write,
    input  logic [31:0] avs_writedata,
    output logic [31:0] avs_readdata,
    // f2sdram read master
    output logic [28:0] avm_address,
    output logic [$clog2(MAX_BURST):0] avm_burstcount,
    output logic        avm_read,
    input  logic        avm_waitrequest,
    input  logic [63:0] avm_readdata,
    input  logic        avm_readdatavalid,
    // ADV7513 audio pins
    output logic        hdmi_mclk,     // on the FPGA, forward with a DDIO/altclkctrl
    output logic        hdmi_sclk,
    output logic        hdmi_lrclk,
    output logic        hdmi_i2s
);
    logic              fifo_wr, fifo_rd, fifo_empty, fifo_full, enable;
    logic [63:0]       fifo_wdata, fifo_rdata;
    logic [FIFO_AW:0]  fifo_level;
    logic              ur_toggle, ur_pulse;
    logic [2:0]        ur_sync;

    audio_ring_reader #(.MAX_BURST(MAX_BURST), .FIFO_AW(FIFO_AW)) u_reader (
        .clk(clk_bus), .rst(rst_bus),
        .avs_address, .avs_read, .avs_write, .avs_writedata, .avs_readdata,
        .avm_address, .avm_burstcount, .avm_read, .avm_waitrequest,
        .avm_readdata, .avm_readdatavalid,
        .fifo_wr, .fifo_wdata, .fifo_level,
        .enable, .underrun_pulse(ur_pulse));

    async_fifo #(.DW(64), .AW(FIFO_AW)) u_fifo (
        .wclk(clk_bus), .wrst(rst_bus), .wr_en(fifo_wr), .wdata(fifo_wdata),
        .wfull(fifo_full), .wlevel(fifo_level),
        .rclk(clk_audio), .rrst(rst_audio), .rd_en(fifo_rd),
        .rdata(fifo_rdata), .rempty(fifo_empty));

    i2s_tx u_i2s (
        .clk(clk_audio), .rst(rst_audio), .enable_async(enable),
        .fifo_empty, .fifo_rdata, .fifo_rd,
        .underrun_toggle(ur_toggle),
        .sclk(hdmi_sclk), .lrclk(hdmi_lrclk), .sdata(hdmi_i2s));

    // toggle -> pulse synchroniser (events are >= 20 us apart)
    always_ff @(posedge clk_bus) begin
        if (rst_bus) ur_sync <= '0;
        else         ur_sync <= {ur_sync[1:0], ur_toggle};
    end
    assign ur_pulse  = ur_sync[2] ^ ur_sync[1];

    assign hdmi_mclk = clk_audio;   // 512 fs
endmodule

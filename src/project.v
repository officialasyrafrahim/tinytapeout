/*
 * "Drop" Part 0 (wakes only) — Gate-optimized edition (<900 gates)
 * VGA 640x480@60Hz, Tiny Tapeout compatible
 * Based on "Drop" by Renaldas Zioma, Erik Hemming, Matthias Kampa (Apache-2.0)
 */

`default_nettype none

module  tt_um_officialasyrafrahim_vgadrop(
  input  wire [7:0] ui_in,    // Dedicated inputs
  output wire [7:0] uo_out,   // Dedicated outputs
  input  wire [7:0] uio_in,   // IOs: Input path
  output wire [7:0] uio_out,  // IOs: Output path
  output wire [7:0] uio_oe,   // IOs: Enable path (0=input, 1=output)
  input  wire       ena,      // always 1 when powered
  input  wire       clk,      // clock (25.175 MHz)
  input  wire       rst_n     // reset_n - low to reset
);

  // VGA signals
  wire hsync;
  wire vsync;
  wire [1:0] R;
  wire [1:0] G;
  wire [1:0] B;

  // TinyVGA PMOD pinout
  assign uo_out  = {hsync, B[0], G[0], R[0], vsync, B[1], G[1], R[1]};
  assign uio_out = 8'd0;
  assign uio_oe  = 8'd0;

  wire _unused_ok = &{ena, ui_in, uio_in, 1'b0};

  // VGA sync and coordinates
  wire [9:0] x;
  wire [9:0] y;
  wire video_active;
  hvsync_generator hvsync_gen(
    .clk(clk),
    .reset(~rst_n),
    .hsync(hsync),
    .vsync(vsync),
    .display_on(video_active),
    .hpos(x),
    .vpos(y)
  );

  // 7-bit frame counter loops Part 0 (0..127)
  reg [6:0] frame;
  always @(posedge clk) begin
    if (~rst_n)
      frame <= 7'd0;
    else if (x == 10'd0 && y == 10'd0)
      frame <= frame + 7'd1;
  end

  // -------------------------------------------------------------------------
  // 1. Distance r = (2*py^2 + px^2) / 32 using ONE time-shared 7x7 squarer
  // -------------------------------------------------------------------------
  wire [6:0] cx4 = {3'b101, frame[6:3]}; // 80 + frame/8  (zero-gate constant add)
  wire [6:0] cy4 = {2'b01,  frame[6:2]}; // 64 + frame/4  (zero-gate constant add)

  wire [7:0] px4 = x[9:2] - {1'b0, cx4}; // signed 8-bit: -95..+79
  wire [7:0] py4 = y[9:2] - {1'b0, cy4}; // signed 8-bit: -95..+67

  // 1's-complement abs avoids carry chains (0.5-block symmetry offset)
  wire [6:0] abs_px4 = px4[7] ? ~px4[6:0] : px4[6:0];
  wire [6:0] abs_py4 = py4[7] ? ~py4[6:0] : py4[6:0];

  wire [6:0]  sq_in  = (x == 10'd640) ? abs_py4 : abs_px4;
  wire [13:0] sq_out = sq_in * sq_in;

  reg [12:0] r1;
  always @(posedge clk) begin
    if (~rst_n)
      r1 <= 13'd0;
    else if (x == 10'd640)
      r1 <= sq_out[12:0]; // py4^2 mod 8192
  end

  wire [12:0] r_half = r1 + sq_out[13:1]; // (2*py4^2 + px4^2) >> 1

  // -------------------------------------------------------------------------
  // 2. Radial wake ripple: dot5 = dot[7:3], dot2 = ((dot^2)*frame) >> 15
  // -------------------------------------------------------------------------
  wire [2:0] shift_r  = (frame[6:4] + 3'd1) >> 1; // 0..4 zoom-on-snare shift
  wire [8:0] r_s      = r_half >> shift_r;
  wire [3:0] inv_f    = ~frame[6:3];              // approx (128 - frame) >> 3

  wire [7:0] dot_prod = r_s[8:1] * inv_f;         // 8x4 truncated multiply
  wire [4:0] dot5     = dot_prod[7:3];            // equivalent to dot[7:3]

  wire [9:0] dot_sq   = dot5 * dot5;              // 5x5 squarer
  wire [5:0] dot2     = dot_sq[9:5] * frame[6:4]; // 5x3 mod-64 wake modulation

  // -------------------------------------------------------------------------
  // 3. Diagonal wakes (full 640x480, factored for mode_a=1, mode_b=1)
  //    stripes = (k+1)*(py - px) + py - px/2, where k = frame[6:5]
  // -------------------------------------------------------------------------
  wire [5:0] p_y_lo = {py4[3:0], y[1:0]};
  wire [6:0] p_x_lo = {px4[4:0], x[1:0]};
  wire [5:0] diff   = p_y_lo - p_x_lo[5:0];
  wire [1:0] k      = frame[6:5];

  wire [5:0] k_diff  = (k[0] ? {diff[4:0], 1'b0} : diff) +
                       (k[1] ? {diff[4:0], 1'b0} : 6'd0);
  wire [5:0] stripes = k_diff + p_y_lo - p_x_lo[6:1];
  wire [5:0] out     = dot2 + stripes;

  // Part 0 wakes monochrome output
  wire pixel = video_active & (&out[5:3]);
  assign {R, G, B} = {6{pixel}};

endmodule

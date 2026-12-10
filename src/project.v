/*
 * "Drop" Part 0 (wakes only) — Pipelined for GF180MCU 1x1 tile timing signoff
 * VGA 640x480@60Hz (25.175 MHz), Tiny Tapeout compatible
 * Based on "Drop" by Renaldas Zioma, Erik Hemming, Matthias Kampa (Apache-2.0)
 */

`default_nettype none

module tt_um_officialasyrafrahim_vgadrop (
  input  wire [7:0] ui_in,    // Dedicated inputs
  output wire [7:0] uo_out,   // Dedicated outputs
  input  wire [7:0] uio_in,   // IOs: Input path
  output wire [7:0] uio_out,  // IOs: Output path
  output wire [7:0] uio_oe,   // IOs: Enable path (0=input, 1=output)
  input  wire       ena,      // always 1 when powered
  input  wire       clk,      // clock (25.175 MHz)
  input  wire       rst_n     // reset_n - low to reset
);

  assign uio_out = 8'd0;
  assign uio_oe  = 8'd0;

  // VGA sync and coordinates
  wire hsync;
  wire vsync;
  wire [9:0] x;
  wire [9:0] y;
  wire video_active;
  hvsync_generator hvsync_gen (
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
  // Stage 1: Coordinate offset and abs on 80x60 grid
  // -------------------------------------------------------------------------
  wire [5:0] cx8 = {3'b101, frame[6:4]};            // 40..47 (x = 320..376)
  wire [5:0] cy8 = 6'd30 + {2'b00, frame[6:3]};     // 30..45 (y = 240..360)

  wire [6:0] px8 = x[9:3] - {1'b0, cx8};            // signed 7-bit: -47..+59
  wire [6:0] py8 = y[9:3] - {1'b0, cy8};            // signed 7-bit: -45..+35

  wire [5:0] abs_px8 = px8[6] ? ~px8[5:0] : px8[5:0];
  wire [5:0] abs_py8 = py8[6] ? ~py8[5:0] : py8[5:0];

  reg [5:0] sq_in_q;
  reg       is_line_y_q;
  always @(posedge clk) begin
    if (~rst_n) begin
      sq_in_q     <= 6'd0;
      is_line_y_q <= 1'b0;
    end else begin
      is_line_y_q <= (x == 10'd640);
      sq_in_q     <= (x == 10'd640) ? abs_py8 : abs_px8;
    end
  end

  // -------------------------------------------------------------------------
  // Stage 2: Shared 6x6 squarer (Y latched on blanking, X live)
  // -------------------------------------------------------------------------
  wire [11:0] sq_out = {6'd0, sq_in_q} * {6'd0, sq_in_q};

  reg [10:0] r1_q;
  reg [10:0] sq_x_q;
  always @(posedge clk) begin
    if (~rst_n) begin
      r1_q   <= 11'd0;
      sq_x_q <= 11'd0;
    end else begin
      if (is_line_y_q)
        r1_q <= sq_out[10:0];
      sq_x_q <= sq_out[11:1];
    end
  end

  // -------------------------------------------------------------------------
  // Stage 3: Elliptical sum and zoom-on-snare barrel shift
  // -------------------------------------------------------------------------
  wire [10:0] r_half    = r1_q + sq_x_q;
  wire [3:0]  shift_tmp = {1'b0, frame[6:4]} + 4'd1;
  wire [2:0]  shift_r   = shift_tmp[3:1];
  wire [10:0] r_shifted = r_half >> shift_r;

  reg [6:0] r_s_q;
  always @(posedge clk) begin
    if (~rst_n)
      r_s_q <= 7'd0;
    else
      r_s_q <= r_shifted[6:0];
  end

  // -------------------------------------------------------------------------
  // Stage 4: Radial zoom scale (7x4 multiply)
  // -------------------------------------------------------------------------
  wire [3:0]  inv_f    = ~frame[6:3];
  wire [10:0] dot_prod = {4'd0, r_s_q} * {7'd0, inv_f};

  reg [3:0] dot4_q;
  always @(posedge clk) begin
    if (~rst_n)
      dot4_q <= 4'd0;
    else
      dot4_q <= dot_prod[6:3];
  end

  // -------------------------------------------------------------------------
  // Stage 5: Radial wake parabola (4x4 squarer + 4x3 multiply)
  // -------------------------------------------------------------------------
  wire [7:0] dot_sq   = {4'd0, dot4_q} * {4'd0, dot4_q};
  wire [6:0] dot2_raw = {3'd0, dot_sq[7:4]} * {4'd0, frame[6:4]};

  reg [5:0] dot2_q;
  always @(posedge clk) begin
    if (~rst_n)
      dot2_q <= 6'd0;
    else
      dot2_q <= {dot2_raw[4:0], 1'b0};
  end

  // -------------------------------------------------------------------------
  // Stage 6: Full-resolution diagonal wakes + dedicated output registers
  // -------------------------------------------------------------------------
  wire [5:0] p_y_lo  = {py8[2:0], y[2:0]};
  wire [6:0] p_x_lo  = {px8[3:0], x[2:0]};
  wire [5:0] diff    = p_y_lo - p_x_lo[5:0];
  wire [1:0] k       = frame[6:5];

  wire [5:0] k_diff  = (k[0] ? {diff[4:0], 1'b0} : diff) +
                       (k[1] ? {diff[4:0], 1'b0} : 6'd0);
  wire [5:0] stripes = k_diff + p_y_lo - p_x_lo[6:1];
  wire [5:0] out     = dot2_q + stripes;

  wire pixel = video_active & (&out[5:3]);

  // Keep 6 separate RGB flip-flops so no single cell drives 6 output loads
  (* keep = "true" *) reg r0_q;
  (* keep = "true" *) reg r1_out_q;
  (* keep = "true" *) reg g0_q;
  (* keep = "true" *) reg g1_q;
  (* keep = "true" *) reg b0_q;
  (* keep = "true" *) reg b1_q;
  reg hsync_q;
  reg vsync_q;

  always @(posedge clk) begin
    if (~rst_n) begin
      r0_q     <= 1'b0;
      r1_out_q <= 1'b0;
      g0_q     <= 1'b0;
      g1_q     <= 1'b0;
      b0_q     <= 1'b0;
      b1_q     <= 1'b0;
      hsync_q  <= 1'b1;
      vsync_q  <= 1'b1;
    end else begin
      r0_q     <= pixel;
      r1_out_q <= pixel;
      g0_q     <= pixel;
      g1_q     <= pixel;
      b0_q     <= pixel;
      b1_q     <= pixel;
      hsync_q  <= hsync;
      vsync_q  <= vsync;
    end
  end

  // TinyVGA PMOD pinout: {hsync, B[0], G[0], R[0], vsync, B[1], G[1], R[1]}
  assign uo_out = {hsync_q, b0_q, g0_q, r0_q, vsync_q, b1_q, g1_q, r1_out_q};

  wire _unused_ok = &{
    ena, ui_in, uio_in,
    shift_tmp[0], r_shifted[10:7],
    dot_prod[10:7], dot_prod[2:0],
    dot_sq[3:0], dot2_raw[6:5],
    out[2:0], 1'b0
  };

endmodule


















































































































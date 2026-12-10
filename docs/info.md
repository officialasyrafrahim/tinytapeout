<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the combined size of all images must be less than 1 MB.
-->

## How it works

Timing (hvsync_generator + frame): Drives 640×480@60Hz VGA sync pulses and ticks a 7-bit frame counter once per screen refresh to loop the animation.

Distance (r_half): Downsamples coordinates 4× and time-shares a single 7×7 squarer (Y during blanking, X during active video) to get elliptical distance from a drifting center.

Ripple (dot5 / dot2): Shifts, scales, and squares r_half with natural bit-wrapping to turn growing distance into pulsing concentric rings.

Wakes & Output (stripes + pixel): Adds full-resolution diagonal bands to those rings to bend them into wakes, lighting a pixel white whenever out[5:3] are all 1.

## How to test

VGA Playground: Paste the module into vga-playground.com for an instant live 60Hz browser render.

Icarus Verilog: Run the testbench locally to verify sync timing and dump a 640×480 .ppm snapshot of frame 16.

Yosys: Run synthesis to 2-input gates or Sky130 standard cells to confirm the design stays under 1,000 gates with zero latches.

## External hardware

VGA PMOD

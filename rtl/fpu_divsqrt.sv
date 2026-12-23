// Iterative divide and square root, one result bit per cycle.
//
// Operands are finite and non-zero, and sqrt operands are positive: fpu_direct takes every other
// case. The result leaves as an unrounded 48-bit magnitude, bit 46 weighing 2^(exp_o - 127), with
// the remainder folded into bit 0 as sticky.
//
// Hold req_i and the operands until done_o, then pulse ack_i.
`default_nettype none
module fpu_divsqrt (
  input  wire logic               clk_i,
  input  wire logic               rst_ni,
  input  wire logic               req_i,
  input  wire logic               ack_i,
  input  wire logic               sqrt_i,
  input  wire logic        [23:0] a_i,     // significand, may have leading zeros
  input  wire logic        [23:0] b_i,
  input  wire logic signed [10:0] exp_i,   // divide: exp_a - exp_b + 127, square root: exp_a
  output      logic               done_o,
  output      logic        [47:0] mag_o,
  output      logic signed [10:0] exp_o
);
  typedef enum logic [1:0] {IDLE, NORM, ITER, DONE} state_e;
  state_e state_q;

  logic        [4:0]  count_q;
  logic        [26:0] rem_q;   // partial remainder, holds a during NORM
  logic        [25:0] div_q;   // divide: divisor, square root: radicand bits still to bring down
  logic        [26:0] res_q;
  logic signed [10:0] exp_q;

  // One subtractor serves both operations.
  //   divide:       rem - divisor
  //   square root:  {rem, next two radicand bits} - {root, 01}
  logic [27:0] minuend, subtrahend;
  logic        fits;
  logic [26:0] kept;  // the new remainder never needs bit 27

  assign minuend    = sqrt_i ? {rem_q[25:0], div_q[25:24]} : {1'b0, rem_q};
  assign subtrahend = sqrt_i ? {res_q[25:0], 2'b01} : {4'd0, div_q[23:0]};
  assign fits       = minuend >= subtrahend;
  assign kept       = fits ? 27'(minuend - subtrahend) : minuend[26:0];

  logic a_ready, b_ready;
  assign a_ready = rem_q[23];
  assign b_ready = sqrt_i || div_q[23];

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      state_q <= IDLE;
    end else begin
      case (state_q)
        IDLE:    if (req_i) state_q <= NORM;
        NORM:    if (a_ready && b_ready) state_q <= ITER;
        ITER:    if (count_q == 5'd0) state_q <= DONE;
        default: if (ack_i) state_q <= IDLE;
      endcase
    end
  end

  always_ff @(posedge clk_i) begin
    case (state_q)
      IDLE: begin
        rem_q <= {3'd0, a_i};
        div_q <= {2'd0, b_i};
        exp_q <= exp_i;
        res_q <= 27'd0;
      end
      NORM: begin
        // Subnormal operands move up one bit per cycle.
        if (!a_ready) rem_q <= rem_q << 1;
        if (!b_ready) div_q <= div_q << 1;
        if (!a_ready && b_ready) exp_q <= exp_q - 11'sd1;
        if (a_ready && !b_ready) exp_q <= exp_q + 11'sd1;
        if (a_ready && b_ready) begin
          if (sqrt_i) begin
            // The unbiased exponent must be even: with an even biased exponent, take 2a instead.
            div_q   <= exp_q[0] ? {1'b0, rem_q[23:0], 1'b0} : {rem_q[23:0], 2'b00};
            rem_q   <= 27'd0;
            exp_q   <= (exp_q + 11'sd127) >>> 1;
            count_q <= 5'd25;  // 26 bits: 1.25
          end else begin
            count_q <= 5'd26;  // 27 bits: 1.26, the leading one is in one of the top two
          end
        end
      end
      ITER: begin
        rem_q   <= sqrt_i ? kept : {kept[25:0], 1'b0};
        res_q   <= {res_q[25:0], fits};
        count_q <= count_q - 5'd1;
        if (sqrt_i) div_q <= div_q << 2;
      end
      default: ;
    endcase
  end

  assign done_o = state_q == DONE;
  assign mag_o  = sqrt_i ? {1'b0, res_q[25:0], 20'd0, rem_q != 27'd0}
                         : {1'b0, res_q, 19'd0, rem_q != 27'd0};
  assign exp_o  = exp_q;
endmodule
`default_nettype wire

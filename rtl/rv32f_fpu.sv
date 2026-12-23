// RV32F execution unit without fused multiply-add.
//
// Five pipeline stages, results in order, valid/ready on both sides. One operation per cycle,
// except that divide and square root wait in S1 for the iterative unit and hold back what follows:
//   S1 classify operands, align the smaller addend, resolve cases that need no rounding
//   S2 add / multiply / shift for float-to-integer
//   S3 count leading zeros, choose the shift
//   S4 shift
//   S5 round and pack
`default_nettype none
module rv32f_fpu #(
  parameter int TAG_W = 5
) (
  input  wire logic             clk_i,
  input  wire logic             rst_ni,

  input  wire logic             valid_i,
  output      logic             ready_o,
  input  wire fpu_pkg::op_e     op_i,
  input  wire logic [2:0]       rm_i,
  input  wire logic [31:0]      a_i,
  input  wire logic [31:0]      b_i,
  input  wire logic [TAG_W-1:0] tag_i,

  output      logic             valid_o,
  input  wire logic             ready_i,
  output      logic [31:0]      result_o,
  output      fpu_pkg::flags_t  flags_o,
  output      logic [TAG_W-1:0] tag_o
);

  // ---------------------------------------------------------------- pipeline control
  logic v1_q, v2_q, v3_q, v4_q, v5_q;
  logic en1, en2, en3, en4, en5;
  logic s1_done;  // low while a divide or square root is running

  assign en5     = !v5_q || ready_i;
  assign en4     = !v4_q || en5;
  assign en3     = !v3_q || en4;
  assign en2     = !v2_q || en3;
  assign en1     = !v1_q || (en2 && s1_done);
  assign ready_o = en1;
  assign valid_o = v5_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      v1_q <= 1'b0;
      v2_q <= 1'b0;
      v3_q <= 1'b0;
      v4_q <= 1'b0;
      v5_q <= 1'b0;
    end else begin
      if (en1) v1_q <= valid_i;
      if (en2) v2_q <= v1_q && s1_done;
      if (en3) v3_q <= v2_q;
      if (en4) v4_q <= v3_q;
      if (en5) v5_q <= v4_q;
    end
  end

  // ---------------------------------------------------------------- S1
  logic        a_sign, a_zero, a_sub, a_inf, a_nan, a_snan;
  logic        b_sign, b_zero, b_inf, b_nan, b_snan;
  logic [7:0]  a_exp, b_exp;
  logic [23:0] a_sig, b_sig;
  logic        unused_b_sub;

  fpu_classify u_class_a (
    .x_i(a_i), .sign_o(a_sign), .exp_o(a_exp), .sig_o(a_sig),
    .zero_o(a_zero), .sub_o(a_sub), .inf_o(a_inf), .nan_o(a_nan), .snan_o(a_snan)
  );
  fpu_classify u_class_b (
    .x_i(b_i), .sign_o(b_sign), .exp_o(b_exp), .sig_o(b_sig),
    .zero_o(b_zero), .sub_o(unused_b_sub), .inf_o(b_inf), .nan_o(b_nan), .snan_o(b_snan)
  );

  logic        dir_hit, dir_nv, dir_dz;
  logic [31:0] dir_result;

  fpu_direct u_direct (
    .op_i, .a_i, .b_i,
    .a_zero_i(a_zero), .a_sub_i(a_sub), .a_inf_i(a_inf), .a_nan_i(a_nan), .a_snan_i(a_snan),
    .b_zero_i(b_zero), .b_inf_i(b_inf), .b_nan_i(b_nan), .b_snan_i(b_snan),
    .hit_o(dir_hit), .result_o(dir_result), .nv_o(dir_nv), .dz_o(dir_dz)
  );

  logic        is_mul, is_f2x, is_x2f, is_div, is_sqrt, is_add;
  logic        swap, b_sign_eff, eff_sub, int_neg;
  logic [7:0]  exp_diff;
  logic [4:0]  align_sh;
  logic [23:0] small_sig;
  logic [26:0] small_ext, small_shifted, small_lost;

  assign is_mul = op_i == fpu_pkg::OP_MUL;
  assign is_f2x = op_i == fpu_pkg::OP_F2I || op_i == fpu_pkg::OP_F2U;
  assign is_x2f = op_i == fpu_pkg::OP_I2F || op_i == fpu_pkg::OP_U2F;

  assign is_div  = op_i == fpu_pkg::OP_DIV;
  assign is_sqrt = op_i == fpu_pkg::OP_SQRT;
  assign is_add  = op_i == fpu_pkg::OP_ADD || op_i == fpu_pkg::OP_SUB;

  assign b_sign_eff = b_sign ^ (op_i == fpu_pkg::OP_SUB);
  assign eff_sub    = a_sign ^ b_sign_eff;
  assign swap       = a_i[30:0] < b_i[30:0];
  assign exp_diff   = swap ? b_exp - a_exp : a_exp - b_exp;
  assign small_sig  = swap ? a_sig : b_sig;

  // Three extra bits (guard, round, sticky) are enough for a correctly rounded sum.
  assign align_sh      = (exp_diff > 8'd27) ? 5'd27 : exp_diff[4:0];
  assign small_ext     = {small_sig, 3'b000};
  assign small_shifted = small_ext >> align_sh;
  assign small_lost    = small_ext & ~(27'h7ff_ffff << align_sh);

  assign int_neg = op_i == fpu_pkg::OP_I2F && a_i[31];

  logic              dir1_q, nv1_q, sign1_q, sub1_q, mul1_q, f2x1_q, x2f1_q, uns1_q;
  logic              dz1_q, iter1_q, sqrt1_q;
  logic [2:0]        rm1_q;
  logic [31:0]       x1_q;     // direct result, integer magnitude, or multiplicand/larger addend
  logic [26:0]       y1_q;     // multiplier or aligned smaller addend
  logic signed [10:0] exp1_q;
  logic              nan1_q;
  logic [TAG_W-1:0]  tag1_q;

  always_ff @(posedge clk_i) begin
    if (en1 && valid_i) begin
      dir1_q <= dir_hit;
      nv1_q  <= dir_nv;
      dz1_q  <= dir_dz;
      iter1_q <= (is_div || is_sqrt) && !dir_hit;
      sqrt1_q <= is_sqrt;
      rm1_q  <= rm_i;
      tag1_q <= tag_i;
      mul1_q <= is_mul;
      f2x1_q <= is_f2x;
      x2f1_q <= is_x2f;
      uns1_q <= op_i == fpu_pkg::OP_F2U;
      nan1_q <= a_nan;
      sub1_q <= eff_sub && is_add;
      y1_q   <= (is_mul || is_div) ? {3'b000, b_sig} : {small_shifted[26:1], small_shifted[0] | (|small_lost)};

      if (dir_hit)     x1_q <= dir_result;
      else if (is_x2f) x1_q <= int_neg ? -a_i : a_i;
      else             x1_q <= {8'd0, (swap && is_add) ? b_sig : a_sig};

      if (is_mul || is_div) sign1_q <= a_sign ^ b_sign;
      else if (is_x2f) sign1_q <= int_neg;
      else if (is_f2x || is_sqrt) sign1_q <= a_sign;
      else             sign1_q <= swap ? b_sign_eff : a_sign;

      if (is_mul)      exp1_q <= signed'({3'd0, a_exp}) + signed'({3'd0, b_exp}) - 11'sd127;
      else if (is_x2f) exp1_q <= 11'sd157;  // bit 31 of the integer lands on bit 47 of the magnitude
      else if (is_f2x) exp1_q <= 11'sd158 - signed'({3'd0, a_exp});  // right shift that leaves the integer part
      else if (is_div) exp1_q <= signed'({3'd0, a_exp}) - signed'({3'd0, b_exp}) + 11'sd127;
      else if (is_sqrt) exp1_q <= signed'({3'd0, a_exp});
      else             exp1_q <= signed'({3'd0, swap ? b_exp : a_exp});
    end
  end

  // ---------------------------------------------------------------- S2
  logic               iter_done;
  logic        [47:0] iter_mag;
  logic signed [10:0] iter_exp;

  fpu_divsqrt u_divsqrt (
    .clk_i, .rst_ni,
    .req_i(v1_q && iter1_q), .ack_i(en2), .sqrt_i(sqrt1_q),
    .a_i(x1_q[23:0]), .b_i(y1_q[23:0]), .exp_i(exp1_q),
    .done_o(iter_done), .mag_o(iter_mag), .exp_o(iter_exp)
  );
  assign s1_done = !iter1_q || iter_done;

  logic [47:0] product;
  logic [27:0] sum;
  logic [47:0] mag2_d;
  logic        sum_zero;

  assign product = x1_q[23:0] * y1_q[23:0];
  assign sum     = sub1_q ? {1'b0, x1_q[23:0], 3'b000} - {1'b0, y1_q}
                          : {1'b0, x1_q[23:0], 3'b000} + {1'b0, y1_q};
  assign sum_zero = sum == 28'd0;

  // Float to integer: 32 integer bits, then the fraction. A value of 2^32 or more is flagged.
  logic               f2x_big;
  logic [5:0]         f2x_sh;
  logic [63:0]        f2x_ext, f2x_shifted;
  logic               f2x_lost;

  assign f2x_big     = exp1_q[10];
  assign f2x_sh      = (exp1_q > 11'sd63) ? 6'd63 : exp1_q[5:0];
  assign f2x_ext     = {x1_q[23:0], 40'd0};
  assign f2x_shifted = f2x_ext >> f2x_sh;
  assign f2x_lost    = |(f2x_ext & ~(64'hffff_ffff_ffff_ffff << f2x_sh));

  always_comb begin
    if (dir1_q)      mag2_d = {16'd0, x1_q};
    else if (iter1_q) mag2_d = iter_mag;
    else if (f2x1_q) mag2_d = {f2x_shifted[63:17], (|f2x_shifted[16:0]) | f2x_lost};
    else if (mul1_q) mag2_d = product;
    else if (x2f1_q) mag2_d = {x1_q, 16'd0};
    else             mag2_d = {sum, 20'd0};
  end

  logic               dir2_q, nv2_q, dz2_q, sign2_q, f2x2_q, uns2_q, nan2_q, big2_q;
  logic [2:0]         rm2_q;
  logic [47:0]        mag2_q;
  logic signed [10:0] exp2_q;
  logic [TAG_W-1:0]   tag2_q;

  always_ff @(posedge clk_i) begin
    if (en2 && v1_q && s1_done) begin
      dir2_q  <= dir1_q;
      nv2_q   <= nv1_q;
      dz2_q   <= dz1_q;
      f2x2_q  <= f2x1_q;
      uns2_q  <= uns1_q;
      nan2_q  <= nan1_q;
      big2_q  <= f2x_big;
      rm2_q   <= rm1_q;
      tag2_q  <= tag1_q;
      exp2_q  <= iter1_q ? iter_exp : exp1_q;
      mag2_q  <= mag2_d;
      // x - x is +0, except -0 when rounding down.
      sign2_q <= (sub1_q && sum_zero) ? rm1_q == fpu_pkg::RDN : sign1_q;
    end
  end

  // ---------------------------------------------------------------- S3
  logic       norm_right;
  logic [5:0] norm_amount;
  logic [9:0] norm_exp;

  fpu_norm_ctrl u_norm_ctrl (
    .mag_i(mag2_q), .exp_i(exp2_q), .right_o(norm_right), .amount_o(norm_amount), .exp_o(norm_exp)
  );

  logic             dir3_q, nv3_q, dz3_q, sign3_q, f2x3_q, uns3_q, nan3_q, big3_q;
  logic             right3_q;
  logic [5:0]       amount3_q;
  logic [2:0]       rm3_q;
  logic [47:0]      mag3_q;
  logic [9:0]       exp3_q;
  logic [TAG_W-1:0] tag3_q;

  always_ff @(posedge clk_i) begin
    if (en3 && v2_q) begin
      dir3_q    <= dir2_q;
      nv3_q     <= nv2_q;
      dz3_q     <= dz2_q;
      sign3_q   <= sign2_q;
      f2x3_q    <= f2x2_q;
      uns3_q    <= uns2_q;
      nan3_q    <= nan2_q;
      big3_q    <= big2_q;
      rm3_q     <= rm2_q;
      tag3_q    <= tag2_q;
      mag3_q    <= mag2_q;
      right3_q  <= norm_right;
      amount3_q <= norm_amount;
      exp3_q    <= norm_exp;
    end
  end

  // ---------------------------------------------------------------- S4
  logic [22:0] norm_frac;
  logic [23:0] norm_rest;

  fpu_norm_shift u_norm_shift (
    .mag_i(mag3_q), .right_i(right3_q), .amount_i(amount3_q), .frac_o(norm_frac), .rest_o(norm_rest)
  );

  logic             dir4_q, nv4_q, dz4_q, sign4_q, f2x4_q, uns4_q, nan4_q, big4_q;
  logic             guard4_q, sticky4_q;
  logic             sub4_q;                // exponent field is 0
  logic             below_g4_q, below4_q;  // guard and sticky one bit lower, for the underflow test
  logic [2:0]       rm4_q;
  logic [32:0]      base4_q;     // {exponent, fraction} or the integer part
  logic [TAG_W-1:0] tag4_q;

  always_ff @(posedge clk_i) begin
    if (en4 && v3_q) begin
      dir4_q  <= dir3_q;
      nv4_q   <= nv3_q;
      dz4_q   <= dz3_q;
      sign4_q <= sign3_q;
      f2x4_q  <= f2x3_q;
      uns4_q  <= uns3_q;
      nan4_q  <= nan3_q;
      big4_q  <= big3_q;
      rm4_q   <= rm3_q;
      tag4_q  <= tag3_q;
      sub4_q  <= exp3_q == 10'd0;
      below_g4_q <= norm_rest[22];
      below4_q   <= |norm_rest[21:0];
      if (dir3_q) begin
        base4_q   <= {1'b0, mag3_q[31:0]};
        guard4_q  <= 1'b0;
        sticky4_q <= 1'b0;
      end else if (f2x3_q) begin
        base4_q   <= {1'b0, mag3_q[47:16]};
        guard4_q  <= mag3_q[15];
        sticky4_q <= |mag3_q[14:0];
      end else begin
        base4_q   <= {exp3_q, norm_frac};
        guard4_q  <= norm_rest[23];
        sticky4_q <= |norm_rest[22:0];
      end
    end
  end

  // ---------------------------------------------------------------- S5
  function automatic logic round_up(input logic [2:0] rm, input logic sign, input logic lsb,
                                    input logic guard, input logic sticky);
    case (rm)
      fpu_pkg::RNE: round_up = guard && (lsb || sticky);
      fpu_pkg::RDN: round_up = sign && (guard || sticky);
      fpu_pkg::RUP: round_up = !sign && (guard || sticky);
      fpu_pkg::RMM: round_up = guard;
      fpu_pkg::RTZ: round_up = 1'b0;
      default:      round_up = 1'b0;
    endcase
  endfunction

  logic        inc, inexact, overflow, to_inf, tiny;
  logic [32:0] rounded;
  logic        int_bad;
  logic [31:0] result_d;
  fpu_pkg::flags_t flags_d;

  assign inexact  = guard4_q || sticky4_q;
  assign inc      = round_up(rm4_q, sign4_q, base4_q[0], guard4_q, sticky4_q);
  assign rounded  = base4_q + {32'd0, inc};
  assign overflow = rounded[32:23] >= 10'd255;
  assign to_inf   = rm4_q == fpu_pkg::RNE || rm4_q == fpu_pkg::RMM ||
                    rm4_q == (sign4_q ? fpu_pkg::RDN : fpu_pkg::RUP);

  // RISC-V detects tininess after rounding: round to 24 bits as if the exponent had no lower
  // limit. Only a value just below 2^-126 (all 24 bits set) can round out of the tiny range.
  assign tiny = sub4_q && !((&base4_q[22:0]) && guard4_q &&
                            round_up(rm4_q, sign4_q, 1'b1, below_g4_q, below4_q));

  always_comb begin
    if (nan4_q || big4_q) int_bad = 1'b1;
    else if (uns4_q)      int_bad = sign4_q ? rounded != 33'd0 : rounded[32];
    else                  int_bad = sign4_q ? rounded > 33'h0_8000_0000 : rounded > 33'h0_7fff_ffff;
  end

  always_comb begin
    flags_d = '0;
    if (dir4_q) begin
      result_d   = base4_q[31:0];
      flags_d.nv = nv4_q;
      flags_d.dz = dz4_q;
    end else if (f2x4_q) begin
      if (int_bad) begin
        flags_d.nv = 1'b1;
        if (sign4_q && !nan4_q) result_d = uns4_q ? 32'd0 : 32'h8000_0000;
        else                    result_d = uns4_q ? 32'hffff_ffff : 32'h7fff_ffff;
      end else begin
        flags_d.nx = inexact;
        result_d   = sign4_q ? -rounded[31:0] : rounded[31:0];
      end
    end else if (overflow) begin
      flags_d.of = 1'b1;
      flags_d.nx = 1'b1;
      result_d   = to_inf ? {sign4_q, 8'hff, 23'd0} : {sign4_q, 8'hfe, 23'h7f_ffff};
    end else begin
      flags_d.nx = inexact;
      flags_d.uf = inexact && tiny;
      result_d   = {sign4_q, rounded[30:0]};
    end
  end

  always_ff @(posedge clk_i) begin
    if (en5 && v4_q) begin
      result_o <= result_d;
      flags_o  <= flags_d;
      tag_o    <= tag4_q;
    end
  end

endmodule
`default_nettype wire

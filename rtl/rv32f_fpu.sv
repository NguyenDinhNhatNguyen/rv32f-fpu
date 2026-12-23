// RV32F execution unit: every computational instruction of the F extension.
//
// Six pipeline stages, results in order, valid/ready on both sides. One operation per cycle,
// except that divide and square root wait in S1 for the iterative unit and hold back what follows:
//   S1 classify operands, compute the alignment, resolve cases that need no rounding
//   S2 multiply, and shift the addend into place
//   S3 add
//   S4 count leading zeros, choose the shift
//   S5 shift
//   S6 round and pack
//
// Add, sub and mul run as a*b + c with a factor of 1 or an addend of 0. Conversions and results
// that need no rounding travel on the addend path with a product of 0.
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
  input  wire logic [31:0]      c_i,      // addend of the fused operations
  input  wire logic [TAG_W-1:0] tag_i,

  output      logic             valid_o,
  input  wire logic             ready_i,
  output      logic [31:0]      result_o,
  output      fpu_pkg::flags_t  flags_o,
  output      logic [TAG_W-1:0] tag_o
);

  // ---------------------------------------------------------------- pipeline control
  logic v1_q, v2_q, v3_q, v4_q, v5_q, v6_q;
  logic en1, en2, en3, en4, en5, en6;
  logic s1_done;  // low while a divide or square root is running

  assign en6     = !v6_q || ready_i;
  assign en5     = !v5_q || en6;
  assign en4     = !v4_q || en5;
  assign en3     = !v3_q || en4;
  assign en2     = !v2_q || en3;
  assign en1     = !v1_q || (en2 && s1_done);
  assign ready_o = en1;
  assign valid_o = v6_q;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      v1_q <= 1'b0;
      v2_q <= 1'b0;
      v3_q <= 1'b0;
      v4_q <= 1'b0;
      v5_q <= 1'b0;
      v6_q <= 1'b0;
    end else begin
      if (en1) v1_q <= valid_i;
      if (en2) v2_q <= v1_q && s1_done;
      if (en3) v3_q <= v2_q;
      if (en4) v4_q <= v3_q;
      if (en5) v5_q <= v4_q;
      if (en6) v6_q <= v5_q;
    end
  end

  // ---------------------------------------------------------------- S1
  logic        a_sign, a_zero, a_sub, a_inf, a_nan, a_snan;
  logic        b_sign, b_zero, b_inf, b_nan, b_snan;
  logic        c_sign, c_zero, c_inf, c_nan, c_snan;
  logic [7:0]  a_exp, b_exp, c_exp;
  logic [23:0] a_sig, b_sig, c_sig;
  logic        unused_b_sub, unused_c_sub;

  fpu_classify u_class_a (
    .x_i(a_i), .sign_o(a_sign), .exp_o(a_exp), .sig_o(a_sig),
    .zero_o(a_zero), .sub_o(a_sub), .inf_o(a_inf), .nan_o(a_nan), .snan_o(a_snan)
  );
  fpu_classify u_class_b (
    .x_i(b_i), .sign_o(b_sign), .exp_o(b_exp), .sig_o(b_sig),
    .zero_o(b_zero), .sub_o(unused_b_sub), .inf_o(b_inf), .nan_o(b_nan), .snan_o(b_snan)
  );
  fpu_classify u_class_c (
    .x_i(c_i), .sign_o(c_sign), .exp_o(c_exp), .sig_o(c_sig),
    .zero_o(c_zero), .sub_o(unused_c_sub), .inf_o(c_inf), .nan_o(c_nan), .snan_o(c_snan)
  );

  logic is_add, is_mul, is_fma, is_arith, is_div, is_sqrt, is_f2x, is_x2f;
  assign is_add   = op_i == fpu_pkg::OP_ADD || op_i == fpu_pkg::OP_SUB;
  assign is_mul   = op_i == fpu_pkg::OP_MUL;
  assign is_fma   = op_i == fpu_pkg::OP_MADD  || op_i == fpu_pkg::OP_MSUB ||
                    op_i == fpu_pkg::OP_NMSUB || op_i == fpu_pkg::OP_NMADD;
  assign is_arith = is_add || is_mul || is_fma;
  assign is_div   = op_i == fpu_pkg::OP_DIV;
  assign is_sqrt  = op_i == fpu_pkg::OP_SQRT;
  assign is_f2x   = op_i == fpu_pkg::OP_F2I || op_i == fpu_pkg::OP_F2U;
  assign is_x2f   = op_i == fpu_pkg::OP_I2F || op_i == fpu_pkg::OP_U2F;

  // Factor m: 1.0 for add and sub, else b.
  logic        m_sign, m_zero, m_inf, m_nan, m_snan;
  logic [7:0]  m_exp;
  logic [23:0] m_sig;
  assign m_sign = !is_add && b_sign;
  assign m_zero = !is_add && b_zero;
  assign m_inf  = !is_add && b_inf;
  assign m_nan  = !is_add && b_nan;
  assign m_snan = !is_add && b_snan;
  assign m_exp  = is_add ? 8'd127 : b_exp;
  assign m_sig  = is_add ? 24'h80_0000 : b_sig;

  // Addend s: b for add and sub, c for the fused operations, 0 for mul.
  logic        s_zero, s_inf, s_nan, s_snan;
  logic [7:0]  s_exp;
  logic [23:0] s_sig;
  assign s_zero = is_add ? b_zero : (is_mul || c_zero);
  assign s_inf  = is_add ? b_inf  : (is_fma && c_inf);
  assign s_nan  = is_add ? b_nan  : (is_fma && c_nan);
  assign s_snan = is_add ? b_snan : (is_fma && c_snan);
  assign s_exp  = is_add ? b_exp  : c_exp;
  assign s_sig  = is_add ? b_sig  : (is_mul ? 24'd0 : c_sig);

  logic p_sign, s_sign, p_zero;
  assign p_sign = a_sign ^ m_sign ^ (op_i == fpu_pkg::OP_NMSUB || op_i == fpu_pkg::OP_NMADD);
  assign p_zero = a_zero || m_zero;
  always_comb begin
    if (is_mul)      s_sign = p_sign;  // a zero product keeps its own sign
    else if (is_add) s_sign = b_sign ^ (op_i == fpu_pkg::OP_SUB);
    else             s_sign = c_sign ^ (op_i == fpu_pkg::OP_MSUB || op_i == fpu_pkg::OP_NMADD);
  end

  logic        dir_hit, dir_nv, dir_dz, spec_hit, spec_nv, no_round;
  logic [31:0] dir_result, spec_result;

  fpu_direct u_direct (
    .op_i, .a_i, .b_i,
    .a_zero_i(a_zero), .a_sub_i(a_sub), .a_inf_i(a_inf), .a_nan_i(a_nan), .a_snan_i(a_snan),
    .b_zero_i(b_zero), .b_inf_i(b_inf), .b_nan_i(b_nan), .b_snan_i(b_snan),
    .hit_o(dir_hit), .result_o(dir_result), .nv_o(dir_nv), .dz_o(dir_dz)
  );
  fpu_fma_special u_special (
    .a_zero_i(a_zero), .a_inf_i(a_inf), .a_nan_i(a_nan), .a_snan_i(a_snan),
    .m_zero_i(m_zero), .m_inf_i(m_inf), .m_nan_i(m_nan), .m_snan_i(m_snan),
    .s_inf_i(s_inf), .s_nan_i(s_nan), .s_snan_i(s_snan), .p_sign_i(p_sign), .s_sign_i(s_sign),
    .hit_o(spec_hit), .result_o(spec_result), .nv_o(spec_nv)
  );
  assign no_round = dir_hit || (is_arith && spec_hit);

  // The addend starts at the top of the magnitude and moves right by the exponent distance.
  // When it is so large that the product lies wholly below its guard bit, the distance is
  // negative. S2 then leaves it at the top, and the product only acts as sticky.
  logic signed [10:0] p_exp, gap;
  assign p_exp = signed'({3'd0, a_exp}) + signed'({3'd0, m_exp}) - 11'sd127;
  assign gap   = p_exp + 11'sd27 - signed'({3'd0, s_exp});

  logic int_neg;
  assign int_neg = op_i == fpu_pkg::OP_I2F && a_i[31];

  logic               dir1_q, nv1_q, dz1_q, f2x1_q, uns1_q, nan1_q;
  logic               iter1_q, sqrt1_q, sub1_q, sign1_q;
  logic [2:0]         rm1_q;
  logic [23:0]        x1_q, y1_q;    // factors, or the operands of divide and square root
  logic [31:0]        s1_q;          // addend, integer, or finished result, left-aligned
  logic signed [10:0] gap1_q;        // right shift of s1_q
  logic signed [10:0] exp1_q;
  logic [TAG_W-1:0]   tag1_q;

  always_ff @(posedge clk_i) begin
    if (en1 && valid_i) begin
      dir1_q  <= no_round;
      nv1_q   <= is_arith ? spec_nv : dir_nv;
      dz1_q   <= dir_dz;
      f2x1_q  <= is_f2x;
      uns1_q  <= op_i == fpu_pkg::OP_F2U;
      nan1_q  <= a_nan;
      iter1_q <= (is_div || is_sqrt) && !dir_hit;
      sqrt1_q <= is_sqrt;
      rm1_q   <= rm_i;
      tag1_q  <= tag_i;
      sub1_q  <= is_arith && !no_round && (p_sign ^ s_sign);

      x1_q <= (no_round || is_f2x || is_x2f) ? 24'd0 : a_sig;
      y1_q <= m_sig;

      if (no_round)    s1_q <= is_arith ? spec_result : dir_result;
      else if (is_x2f) s1_q <= int_neg ? -a_i : a_i;
      else if (is_f2x) s1_q <= {a_sig, 8'd0};
      else             s1_q <= {s_sig, 8'd0};

      if (no_round || is_x2f) gap1_q <= 11'sd0;
      else if (is_f2x)        gap1_q <= 11'sd158 - signed'({3'd0, a_exp});
      else                    gap1_q <= (p_zero || s_zero) ? 11'sd0 : gap;

      if (is_x2f)       sign1_q <= int_neg;
      else if (is_f2x)  sign1_q <= a_sign;
      else              sign1_q <= p_sign && !is_sqrt;

      if (is_x2f)       exp1_q <= 11'sd157;  // bit 31 of the integer is the top bit
      else if (is_div)  exp1_q <= signed'({3'd0, a_exp}) - signed'({3'd0, b_exp}) + 11'sd127;
      else if (is_sqrt) exp1_q <= signed'({3'd0, a_exp});
      else if (p_zero)  exp1_q <= signed'({3'd0, s_exp}) - 11'sd1;
      else              exp1_q <= p_exp + 11'sd26;
    end
  end

  // ---------------------------------------------------------------- S2
  logic               iter_done;
  logic        [47:0] iter_mag;
  logic signed [10:0] iter_exp;

  fpu_divsqrt u_divsqrt (
    .clk_i, .rst_ni,
    .req_i(v1_q && iter1_q), .ack_i(en2), .sqrt_i(sqrt1_q),
    .a_i(x1_q), .b_i(y1_q), .exp_i(exp1_q),
    .done_o(iter_done), .mag_o(iter_mag), .exp_o(iter_exp)
  );
  assign s1_done = !iter1_q || iter_done;

  logic [6:0]       align_sh;
  logic [fpu_pkg::MAG_W-1:0] s_ext, s_shifted, s_lost;
  always_comb begin
    if (gap1_q[10])            align_sh = 7'd0;
    else if (gap1_q > 11'sd77) align_sh = 7'd77;
    else                       align_sh = gap1_q[6:0];
  end
  assign s_ext     = {s1_q, 45'd0};
  assign s_shifted = s_ext >> align_sh;
  assign s_lost    = s_ext & ~({fpu_pkg::MAG_W{1'b1}} << align_sh);

  logic             dir2_q, nv2_q, dz2_q, f2x2_q, uns2_q, nan2_q, big2_q;
  logic [2:0]       rm2_q;
  logic [TAG_W-1:0] tag2_q;
  logic               sub2_q, sign2_q;
  logic [47:0]        prod2_q;
  logic [fpu_pkg::MAG_W-1:0] s2_q;
  logic signed [10:0] exp2_q;

  always_ff @(posedge clk_i) begin
    if (en2 && v1_q && s1_done) begin
      dir2_q <= dir1_q;
      nv2_q <= nv1_q;
      dz2_q <= dz1_q;
      f2x2_q <= f2x1_q;
      uns2_q <= uns1_q;
      nan2_q <= nan1_q;
      rm2_q <= rm1_q;
      tag2_q <= tag1_q;
      big2_q <= gap1_q[10];
      sub2_q <= sub1_q;
      sign2_q <= sign1_q;
      // With the addend on top, the magnitude counts from the exponent of the addend.
      if (iter1_q)         exp2_q <= iter_exp;
      else if (gap1_q[10]) exp2_q <= exp1_q - gap1_q;
      else                 exp2_q <= exp1_q;
      prod2_q <= iter1_q ? 48'd0 : x1_q * y1_q;
      s2_q    <= iter1_q ? {iter_mag, 29'd0} : {s_shifted[fpu_pkg::MAG_W-1:1], s_shifted[0] | (|s_lost)};
    end
  end

  // ---------------------------------------------------------------- S3
  logic [fpu_pkg::MAG_W-1:0] prod_ext, sum, s_minus_p;
  logic [fpu_pkg::MAG_W:0]   p_minus_s;

  assign prod_ext  = {26'd0, prod2_q, 3'd0};
  assign sum       = prod_ext + s2_q;
  assign p_minus_s = {1'b0, prod_ext} - {1'b0, s2_q};
  assign s_minus_p = s2_q - prod_ext;

  logic             dir3_q, nv3_q, dz3_q, f2x3_q, uns3_q, nan3_q, big3_q;
  logic [2:0]       rm3_q;
  logic [TAG_W-1:0] tag3_q;
  logic               sign3_q;
  logic [fpu_pkg::MAG_W-1:0] mag3_q;
  logic signed [10:0] exp3_q;

  always_ff @(posedge clk_i) begin
    if (en3 && v2_q) begin
      dir3_q <= dir2_q;
      nv3_q <= nv2_q;
      dz3_q <= dz2_q;
      f2x3_q <= f2x2_q;
      uns3_q <= uns2_q;
      nan3_q <= nan2_q;
      big3_q <= big2_q;
      rm3_q <= rm2_q;
      tag3_q <= tag2_q;
      exp3_q <= exp2_q;
      if (!sub2_q) begin
        mag3_q  <= sum;
        sign3_q <= sign2_q;
      end else if (p_minus_s[fpu_pkg::MAG_W]) begin
        mag3_q  <= s_minus_p;
        sign3_q <= !sign2_q;
      end else begin
        mag3_q  <= p_minus_s[fpu_pkg::MAG_W-1:0];
        // x - x is +0, except -0 when rounding down.
        sign3_q <= (p_minus_s == '0) ? rm2_q == fpu_pkg::RDN : sign2_q;
      end
    end
  end

  // ---------------------------------------------------------------- S4
  logic       norm_right;
  logic [6:0] norm_amount;
  logic [9:0] norm_exp;

  fpu_norm_ctrl u_norm_ctrl (
    .mag_i(mag3_q), .exp_i(exp3_q), .right_o(norm_right), .amount_o(norm_amount), .exp_o(norm_exp)
  );

  logic             dir4_q, nv4_q, dz4_q, f2x4_q, uns4_q, nan4_q, big4_q;
  logic [2:0]       rm4_q;
  logic [TAG_W-1:0] tag4_q;
  logic               sign4_q, right4_q;
  logic [6:0]         amount4_q;
  logic [fpu_pkg::MAG_W-1:0] mag4_q;
  logic [9:0]         exp4_q;

  always_ff @(posedge clk_i) begin
    if (en4 && v3_q) begin
      dir4_q <= dir3_q;
      nv4_q <= nv3_q;
      dz4_q <= dz3_q;
      f2x4_q <= f2x3_q;
      uns4_q <= uns3_q;
      nan4_q <= nan3_q;
      big4_q <= big3_q;
      rm4_q <= rm3_q;
      tag4_q <= tag3_q;
      sign4_q   <= sign3_q;
      mag4_q    <= mag3_q;
      right4_q  <= norm_right;
      amount4_q <= norm_amount;
      exp4_q    <= norm_exp;
    end
  end

  // ---------------------------------------------------------------- S5
  logic [22:0] norm_frac;
  logic [fpu_pkg::MAG_W-25:0] norm_rest;

  fpu_norm_shift u_norm_shift (
    .mag_i(mag4_q), .right_i(right4_q), .amount_i(amount4_q), .frac_o(norm_frac), .rest_o(norm_rest)
  );

  logic             dir5_q, nv5_q, dz5_q, f2x5_q, uns5_q, nan5_q, big5_q;
  logic [2:0]       rm5_q;
  logic [TAG_W-1:0] tag5_q;
  logic             sign5_q;
  logic             guard5_q, sticky5_q;
  logic             sub5_q;                // exponent field is 0
  logic             below_g5_q, below5_q;  // guard and sticky one bit lower, for the underflow test
  logic [32:0]      base5_q;               // {exponent, fraction}, integer part, or finished result

  always_ff @(posedge clk_i) begin
    if (en5 && v4_q) begin
      dir5_q <= dir4_q;
      nv5_q <= nv4_q;
      dz5_q <= dz4_q;
      f2x5_q <= f2x4_q;
      uns5_q <= uns4_q;
      nan5_q <= nan4_q;
      big5_q <= big4_q;
      rm5_q <= rm4_q;
      tag5_q <= tag4_q;
      sign5_q    <= sign4_q;
      sub5_q     <= exp4_q == 10'd0;
      below_g5_q <= norm_rest[51];
      below5_q   <= |norm_rest[50:0];
      if (dir4_q || f2x4_q) begin
        base5_q   <= {1'b0, mag4_q[76:45]};
        guard5_q  <= mag4_q[44];
        sticky5_q <= |mag4_q[43:0];
      end else begin
        base5_q   <= {exp4_q, norm_frac};
        guard5_q  <= norm_rest[52];
        sticky5_q <= |norm_rest[51:0];
      end
    end
  end

  // ---------------------------------------------------------------- S6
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

  assign inexact  = guard5_q || sticky5_q;
  assign inc      = round_up(rm5_q, sign5_q, base5_q[0], guard5_q, sticky5_q);
  assign rounded  = base5_q + {32'd0, inc};
  assign overflow = rounded[32:23] >= 10'd255;
  assign to_inf   = rm5_q == fpu_pkg::RNE || rm5_q == fpu_pkg::RMM ||
                    rm5_q == (sign5_q ? fpu_pkg::RDN : fpu_pkg::RUP);

  // RISC-V detects tininess after rounding: round to 24 bits as if the exponent had no lower
  // limit. Only a value just below 2^-126 (all 24 bits set) can round out of the tiny range.
  assign tiny = sub5_q && !((&base5_q[22:0]) && guard5_q &&
                            round_up(rm5_q, sign5_q, 1'b1, below_g5_q, below5_q));

  always_comb begin
    if (nan5_q || big5_q) int_bad = 1'b1;
    else if (uns5_q)      int_bad = sign5_q ? rounded != 33'd0 : rounded[32];
    else                  int_bad = sign5_q ? rounded > 33'h0_8000_0000 : rounded > 33'h0_7fff_ffff;
  end

  always_comb begin
    flags_d = '0;
    if (dir5_q) begin
      result_d   = base5_q[31:0];
      flags_d.nv = nv5_q;
      flags_d.dz = dz5_q;
    end else if (f2x5_q) begin
      if (int_bad) begin
        flags_d.nv = 1'b1;
        if (sign5_q && !nan5_q) result_d = uns5_q ? 32'd0 : 32'h8000_0000;
        else                    result_d = uns5_q ? 32'hffff_ffff : 32'h7fff_ffff;
      end else begin
        flags_d.nx = inexact;
        result_d   = sign5_q ? -rounded[31:0] : rounded[31:0];
      end
    end else if (overflow) begin
      flags_d.of = 1'b1;
      flags_d.nx = 1'b1;
      result_d   = to_inf ? {sign5_q, 8'hff, 23'd0} : {sign5_q, 8'hfe, 23'h7f_ffff};
    end else begin
      flags_d.nx = inexact;
      flags_d.uf = inexact && tiny;
      result_d   = {sign5_q, rounded[30:0]};
    end
  end

  always_ff @(posedge clk_i) begin
    if (en6 && v5_q) begin
      result_o <= result_d;
      flags_o  <= flags_d;
      tag_o    <= tag5_q;
    end
  end

endmodule
`default_nettype wire

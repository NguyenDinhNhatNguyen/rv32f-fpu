// NaN and infinity cases of a*m + s, which covers add, sub, mul and the fused operations.
`default_nettype none
module fpu_fma_special (
  input  wire logic        a_zero_i, a_inf_i, a_nan_i, a_snan_i,
  input  wire logic        m_zero_i, m_inf_i, m_nan_i, m_snan_i,
  input  wire logic        s_inf_i, s_nan_i, s_snan_i,
  input  wire logic        p_sign_i,   // sign of the product
  input  wire logic        s_sign_i,   // sign of the addend as it is added
  output      logic        hit_o,
  output      logic [31:0] result_o,
  output      logic        nv_o
);
  logic p_inf, inf_times_zero, inf_minus_inf, any_nan;

  assign any_nan        = a_nan_i || m_nan_i || s_nan_i;
  assign p_inf          = (a_inf_i || m_inf_i) && !any_nan;
  assign inf_times_zero = (a_inf_i && m_zero_i) || (a_zero_i && m_inf_i);
  assign inf_minus_inf  = p_inf && s_inf_i && p_sign_i != s_sign_i;

  assign hit_o = any_nan || p_inf || s_inf_i;
  // inf * 0 is invalid even when the addend is a quiet NaN.
  assign nv_o  = a_snan_i || m_snan_i || s_snan_i || inf_times_zero || inf_minus_inf;

  always_comb begin
    if (any_nan || inf_times_zero || inf_minus_inf) result_o = fpu_pkg::CANONICAL_NAN;
    else if (p_inf)                                 result_o = {p_sign_i, 8'hff, 23'd0};
    else                                            result_o = {s_sign_i, 8'hff, 23'd0};
  end
endmodule
`default_nettype wire

// Splits a single-precision operand into fields and classifies it.
`default_nettype none
module fpu_classify (
  input  wire logic [31:0] x_i,
  output      logic        sign_o,
  output      logic [7:0]  exp_o,   // biased, subnormals read as 1
  output      logic [23:0] sig_o,   // hidden bit included, subnormals not normalised
  output      logic        zero_o,
  output      logic        sub_o,
  output      logic        inf_o,
  output      logic        nan_o,
  output      logic        snan_o
);
  logic exp_zero, exp_ones, frac_zero;

  assign exp_zero  = x_i[30:23] == 8'd0;
  assign exp_ones  = x_i[30:23] == 8'hff;
  assign frac_zero = x_i[22:0] == 23'd0;

  assign sign_o = x_i[31];
  assign exp_o  = exp_zero ? 8'd1 : x_i[30:23];
  assign sig_o  = {!exp_zero, x_i[22:0]};
  assign zero_o = exp_zero && frac_zero;
  assign sub_o  = exp_zero && !frac_zero;
  assign inf_o  = exp_ones && frac_zero;
  assign nan_o  = exp_ones && !frac_zero;
  assign snan_o = nan_o && !x_i[22];
endmodule
`default_nettype wire

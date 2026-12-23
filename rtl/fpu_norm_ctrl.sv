// First half of normalisation: finds how far to shift a 48-bit magnitude, and the exponent.
//
// Input value = mag * 2^(exp - 127 - 46). exp_o is the biased exponent field of the result,
// 0 when the result is subnormal or zero.
`default_nettype none
module fpu_norm_ctrl (
  input  wire logic        [47:0] mag_i,
  input  wire logic signed [10:0] exp_i,
  output      logic               right_o,  // 1: shift right, 0: shift left
  output      logic        [5:0]  amount_o,
  output      logic        [9:0]  exp_o
);
  // Leading-zero count: each 4-bit group reports whether it is empty and its own count, then
  // the first non-empty group is picked. An all-zero magnitude counts 48.
  logic [11:0] empty;       // index 0 is the most significant group
  logic [1:0]  low [12];
  logic [3:0]  group;
  logic [5:0]  lz;

  for (genvar g = 0; g < 12; g++) begin : g_group
    logic [3:0] n;
    assign n        = mag_i[47 - 4*g -: 4];
    assign empty[g] = n == 4'd0;
    assign low[g]   = {n[3:2] == 2'd0, !n[3] && (n[2] || !n[1])};
  end

  always_comb begin
    group[3] = &empty[7:0];
    group[2] = group[3] ? &empty[11:8] : &empty[3:0];
    case (group[3:2])
      2'd0:    group[1:0] = first(empty[2:0]);
      2'd1:    group[1:0] = first(empty[6:4]);
      2'd2:    group[1:0] = first(empty[10:8]);
      default: group[1:0] = 2'd0;
    endcase
  end
  assign lz = {group, (group < 4'd12) ? low[group] : 2'd0};

  // Index of the first 0 in e, starting at bit 0, or 3 if there is none.
  function automatic logic [1:0] first(input logic [2:0] e);
    first = {e[0] && e[1], e[0] && (!e[1] || e[2])};
  endfunction

  logic signed [10:0] diff, neg_exp;
  logic               normal;

  assign diff    = exp_i - signed'({5'd0, lz});
  assign neg_exp = -exp_i;
  assign normal  = !diff[10];

  // A subnormal result keeps its leading zeros: shift only until the exponent reaches 1.
  assign right_o = exp_i[10];
  always_comb begin
    if (right_o)     amount_o = (neg_exp > 11'sd48) ? 6'd48 : neg_exp[5:0];
    else if (normal) amount_o = lz;
    else             amount_o = exp_i[5:0];
  end

  assign exp_o = (normal && !(&empty)) ? diff[9:0] + 10'd1 : 10'd0;
endmodule
`default_nettype wire

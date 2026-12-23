// First half of normalisation: finds how far to shift the magnitude, and the exponent.
//
// Bit MAG_W-2 of the magnitude has the weight 2^(exp - 127). exp_o is the biased exponent field
// of the result, 0 when the result is subnormal or zero.
`default_nettype none
module fpu_norm_ctrl (
  input  wire logic        [fpu_pkg::MAG_W-1:0] mag_i,
  input  wire logic signed [10:0]               exp_i,
  output      logic                             right_o,  // 1: shift right, 0: shift left
  output      logic        [6:0]                amount_o,
  output      logic        [9:0]                exp_o
);
  // Leading-zero count: each 4-bit group reports whether it is empty and its own count, groups
  // are gathered in blocks of 4, then the first block and group that are not empty are picked.
  // Three ones pad the magnitude to 80 bits, so an all-zero magnitude counts 77.
  logic [79:0] pad;
  logic [1:0]  low       [20];  // index 0 is the most significant group
  logic [3:0]  block_empty;     // the last block holds the padding and is never empty
  logic [3:0]  block_low [5];
  logic [2:0]  block;
  logic [6:0]  lz;

  assign pad = {mag_i, 3'b111};

  // Index of the first 0 in e, starting at bit 0, or 3 if there is none.
  function automatic logic [1:0] first(input logic [2:0] e);
    first = {e[0] && e[1], e[0] && (!e[1] || e[2])};
  endfunction

  for (genvar b = 0; b < 5; b++) begin : g_block
    logic [2:0] empty;
    logic [1:0] pick;
    for (genvar g = 0; g < 4; g++) begin : g_group
      // verilator lint_off UNUSEDSIGNAL
      logic [3:0] n;  // bit 0 of the last group in a block has no use
      // verilator lint_on UNUSEDSIGNAL
      assign n = pad[79 - 16*b - 4*g -: 4];
      if (g < 3) begin : g_empty
        assign empty[g] = n == 4'd0;
      end
      assign low[4*b + g] = {n[3:2] == 2'd0, !n[3] && (n[2] || !n[1])};
    end
    if (b < 4) begin : g_block_empty
      assign block_empty[b] = pad[79 - 16*b -: 16] == 16'd0;
    end
    assign pick = first(empty);
    always_comb begin
      case (pick)
        2'd0:    block_low[b] = {pick, low[4*b]};
        2'd1:    block_low[b] = {pick, low[4*b + 1]};
        2'd2:    block_low[b] = {pick, low[4*b + 2]};
        default: block_low[b] = {pick, low[4*b + 3]};
      endcase
    end
  end

  always_comb begin
    if (!block_empty[0])      block = 3'd0;
    else if (!block_empty[1]) block = 3'd1;
    else if (!block_empty[2]) block = 3'd2;
    else if (!block_empty[3]) block = 3'd3;
    else                      block = 3'd4;
  end
  always_comb begin
    case (block)
      3'd0:    lz = {block, block_low[0]};
      3'd1:    lz = {block, block_low[1]};
      3'd2:    lz = {block, block_low[2]};
      3'd3:    lz = {block, block_low[3]};
      default: lz = {block, block_low[4]};
    endcase
  end

  logic signed [10:0] diff, neg_exp;
  logic               normal;

  assign diff    = exp_i - signed'({4'd0, lz});
  assign neg_exp = -exp_i;
  assign normal  = !diff[10];

  // A subnormal result keeps its leading zeros: shift only until the exponent reaches 1.
  assign right_o = exp_i[10];
  always_comb begin
    if (right_o)     amount_o = (neg_exp > 11'sd77) ? 7'd77 : neg_exp[6:0];
    else if (normal) amount_o = lz;
    else             amount_o = exp_i[6:0];
  end

  assign exp_o = (normal && lz != 7'd77) ? diff[9:0] + 10'd1 : 10'd0;
endmodule
`default_nettype wire

// Second half of normalisation: the shift. frac_o is the 23-bit fraction, rest_o the bits below
// it, with everything shifted out on the right ORed into rest_o[0].
`default_nettype none
module fpu_norm_shift (
  input  wire logic [fpu_pkg::MAG_W-1:0]  mag_i,
  input  wire logic                       right_i,
  input  wire logic [6:0]                 amount_i,
  output      logic [22:0]                frac_o,
  output      logic [fpu_pkg::MAG_W-25:0] rest_o
);
  logic [fpu_pkg::MAG_W-1:0] lost;
  logic                      unused_hidden;  // implied by the exponent field

  assign lost = mag_i & ~({fpu_pkg::MAG_W{1'b1}} << amount_i);

  always_comb begin
    if (right_i) begin
      {unused_hidden, frac_o, rest_o} = mag_i >> amount_i;
      rest_o[0] = rest_o[0] | (|lost);
    end else begin
      {unused_hidden, frac_o, rest_o} = mag_i << amount_i;
    end
  end
endmodule
`default_nettype wire

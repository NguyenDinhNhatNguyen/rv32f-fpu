// Registers every port of the FPU so that timing covers only paths between flip-flops.
`default_nettype none
module synth_wrap (
  input  wire logic clk_i, rst_ni, valid_i, ready_i,
  input  wire logic [4:0]  op_i,
  input  wire logic [2:0]  rm_i,
  input  wire logic [31:0] a_i, b_i, c_i,
  input  wire logic [4:0]  tag_i,
  output      logic ready_o, valid_o,
  output      logic [31:0] result_o,
  output      logic [4:0]  flags_o, tag_o
);
  logic        valid_q, ready_q, ready_d, valid_d;
  logic [4:0]  op_q;
  logic [2:0]  rm_q;
  logic [31:0] a_q, b_q, c_q, result_d;
  logic [4:0]  tag_q, flags_d, tag_d;
  always_ff @(posedge clk_i) begin
    {valid_q, ready_q, op_q, rm_q, a_q, b_q, c_q, tag_q} <= {valid_i, ready_i, op_i, rm_i, a_i, b_i, c_i, tag_i};
    {ready_o, valid_o, result_o, flags_o, tag_o}    <= {ready_d, valid_d, result_d, flags_d, tag_d};
  end
  rv32f_fpu u_fpu (
    .clk_i(clk_i), .rst_ni(rst_ni), .valid_i(valid_q), .ready_o(ready_d), .op_i(op_q), .rm_i(rm_q),
    .a_i(a_q), .b_i(b_q), .c_i(c_q), .tag_i(tag_q), .valid_o(valid_d), .ready_i(ready_q),
    .result_o(result_d), .flags_o(flags_d), .tag_o(tag_d)
  );
endmodule
`default_nettype wire

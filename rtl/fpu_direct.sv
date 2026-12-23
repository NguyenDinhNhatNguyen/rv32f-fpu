// Results that need no rounding: sign injection, min/max, compare, classify, and the
// special operands of add, sub, mul, div and sqrt. hit_o = 0 means the arithmetic path decides.
`default_nettype none
module fpu_direct (
  input  wire fpu_pkg::op_e    op_i,
  input  wire logic [31:0]     a_i,
  input  wire logic [31:0]     b_i,
  input  wire logic            a_zero_i, a_sub_i, a_inf_i, a_nan_i, a_snan_i,
  input  wire logic            b_zero_i, b_inf_i, b_nan_i, b_snan_i,
  output      logic            hit_o,
  output      logic [31:0]     result_o,
  output      logic            nv_o,
  output      logic            dz_o
);
  logic any_nan, any_snan, both_zero;
  logic lt_total;   // a < b with -0 < +0, meaningless for NaN
  logic lt, eq;
  logic b_sign_eff;

  assign any_nan    = a_nan_i || b_nan_i;
  assign any_snan   = a_snan_i || b_snan_i;
  assign both_zero  = a_zero_i && b_zero_i;
  assign b_sign_eff = b_i[31] ^ (op_i == fpu_pkg::OP_SUB);

  always_comb begin
    if (a_i[31] != b_i[31]) lt_total = a_i[31];
    else if (a_i[31])       lt_total = a_i[30:0] > b_i[30:0];
    else                    lt_total = a_i[30:0] < b_i[30:0];
  end
  assign eq = !any_nan && (both_zero || a_i == b_i);
  assign lt = !any_nan && !both_zero && lt_total;

  always_comb begin
    hit_o    = 1'b1;
    result_o = 32'd0;
    nv_o     = 1'b0;
    dz_o     = 1'b0;
    case (op_i)
      fpu_pkg::OP_ADD, fpu_pkg::OP_SUB: begin
        if (any_nan) begin
          result_o = fpu_pkg::CANONICAL_NAN;
          nv_o     = any_snan;
        end else if (a_inf_i && b_inf_i && a_i[31] != b_sign_eff) begin
          result_o = fpu_pkg::CANONICAL_NAN;
          nv_o     = 1'b1;
        end else if (a_inf_i) begin
          result_o = a_i;
        end else if (b_inf_i) begin
          result_o = {b_sign_eff, b_i[30:0]};
        end else begin
          hit_o = 1'b0;
        end
      end
      fpu_pkg::OP_MUL: begin
        if (any_nan) begin
          result_o = fpu_pkg::CANONICAL_NAN;
          nv_o     = any_snan;
        end else if ((a_inf_i && b_zero_i) || (a_zero_i && b_inf_i)) begin
          result_o = fpu_pkg::CANONICAL_NAN;
          nv_o     = 1'b1;
        end else if (a_inf_i || b_inf_i) begin
          result_o = {a_i[31] ^ b_i[31], 8'hff, 23'd0};
        end else begin
          hit_o = 1'b0;
        end
      end
      fpu_pkg::OP_DIV: begin
        if (any_nan) begin
          result_o = fpu_pkg::CANONICAL_NAN;
          nv_o     = any_snan;
        end else if ((a_inf_i && b_inf_i) || both_zero) begin
          result_o = fpu_pkg::CANONICAL_NAN;
          nv_o     = 1'b1;
        end else if (a_inf_i || b_zero_i) begin
          result_o = {a_i[31] ^ b_i[31], 8'hff, 23'd0};
          dz_o     = !a_inf_i;
        end else if (a_zero_i || b_inf_i) begin
          result_o = {a_i[31] ^ b_i[31], 31'd0};
        end else begin
          hit_o = 1'b0;
        end
      end
      fpu_pkg::OP_SQRT: begin
        if (a_nan_i) begin
          result_o = fpu_pkg::CANONICAL_NAN;
          nv_o     = a_snan_i;
        end else if (a_zero_i) begin
          result_o = a_i;  // sqrt(-0) = -0
        end else if (a_i[31]) begin
          result_o = fpu_pkg::CANONICAL_NAN;
          nv_o     = 1'b1;
        end else if (a_inf_i) begin
          result_o = a_i;
        end else begin
          hit_o = 1'b0;
        end
      end
      fpu_pkg::OP_SGNJ:  result_o = {b_i[31], a_i[30:0]};
      fpu_pkg::OP_SGNJN: result_o = {!b_i[31], a_i[30:0]};
      fpu_pkg::OP_SGNJX: result_o = {a_i[31] ^ b_i[31], a_i[30:0]};
      fpu_pkg::OP_MIN, fpu_pkg::OP_MAX: begin
        nv_o = any_snan;
        if (a_nan_i && b_nan_i) result_o = fpu_pkg::CANONICAL_NAN;
        else if (a_nan_i)       result_o = b_i;
        else if (b_nan_i)       result_o = a_i;
        else                    result_o = (lt_total == (op_i == fpu_pkg::OP_MIN)) ? a_i : b_i;
      end
      fpu_pkg::OP_EQ: begin
        result_o = {31'd0, eq};
        nv_o     = any_snan;
      end
      fpu_pkg::OP_LT: begin
        result_o = {31'd0, lt};
        nv_o     = any_nan;
      end
      fpu_pkg::OP_LE: begin
        result_o = {31'd0, lt || eq};
        nv_o     = any_nan;
      end
      fpu_pkg::OP_CLASS: begin
        result_o[0] = a_i[31] && a_inf_i;
        result_o[1] = a_i[31] && !a_inf_i && !a_nan_i && !a_sub_i && !a_zero_i;
        result_o[2] = a_i[31] && a_sub_i;
        result_o[3] = a_i[31] && a_zero_i;
        result_o[4] = !a_i[31] && a_zero_i;
        result_o[5] = !a_i[31] && a_sub_i;
        result_o[6] = !a_i[31] && !a_inf_i && !a_nan_i && !a_sub_i && !a_zero_i;
        result_o[7] = !a_i[31] && a_inf_i;
        result_o[8] = a_snan_i;
        result_o[9] = a_nan_i && !a_snan_i;
      end
      default: hit_o = 1'b0;
    endcase
  end
endmodule
`default_nettype wire

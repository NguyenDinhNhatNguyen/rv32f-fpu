// Formal checker for rv32f_fpu, written from README.md (commit b678872) and the RISC-V Unprivileged ISA
// 20250508, chapter 20 (F extension 2.2). It reads only the ports of rv32f_fpu.
//
// One file, two property layers over the same reference logic:
//   - default (Q3AFORMAL, Event Mask profile): concurrent SVA, the checker is bound into rv32f_fpu.
//   - FV_SBY  (SymbiYosys, open-source Yosys): immediate assert/assume/cover in clocked always blocks,
//     because Yosys without Verific rejects bind, clocked assert property, |-> and ##N (probe 2026-12-30).
// Plan: formal/rv32f_fpu_formal_test_plan.md. Every ok_* signal is one integrated behavior (R-023); it is
// computed once here so both tools check the same rule.
module rv32f_fpu_fv_mon #(
  parameter int TAG_W = 5
) (
  input wire logic             clk_i,
  input wire logic             rst_ni,
  input wire logic             valid_i,
  input wire logic             ready_o,
  input wire fpu_pkg::op_e     op_i,
  input wire logic [2:0]       rm_i,
  input wire logic [31:0]      a_i,
  input wire logic [31:0]      b_i,
  input wire logic [31:0]      c_i,
  input wire logic [TAG_W-1:0] tag_i,
  input wire logic             valid_o,
  input wire logic             ready_i,
  input wire logic [31:0]      result_o,
  input wire fpu_pkg::flags_t  flags_o,
  input wire logic [TAG_W-1:0] tag_o
);
  localparam logic [3:0] DEPTH   = 4'd8;   // SR-004: larger than the 6 stages; the capacity check uses it
  localparam logic [5:0] LAT     = 6'd6;   // README "What it does": every operation except fdiv/fsqrt
  localparam logic [5:0] LAT_MAX = 6'd58;  // README: fdiv.s up to 58 cycles with subnormal operands

  localparam logic [4:0] F_NONE = 5'b00000;
  localparam logic [4:0] F_NV   = 5'b10000;
  localparam logic [4:0] F_DZ   = 5'b01000;

  // ---------------------------------------------------------------- operand classes (IEEE 754 binary32)
  function automatic logic f_nan (input logic [31:0] x); f_nan  = x[30:23] == 8'hff && x[22:0] != 0; endfunction
  function automatic logic f_snan(input logic [31:0] x); f_snan = f_nan(x) && !x[22];                endfunction
  function automatic logic f_inf (input logic [31:0] x); f_inf  = x[30:23] == 8'hff && x[22:0] == 0; endfunction
  function automatic logic f_zero(input logic [31:0] x); f_zero = x[30:0] == 0;                      endfunction
  function automatic logic f_sub (input logic [31:0] x); f_sub  = x[30:23] == 0 && x[22:0] != 0;    endfunction

  // a < b for two non-NaN values; -0 and +0 are equal (IEEE 754 comparison, RISC-V 20.8)
  function automatic logic f_lt(input logic [31:0] a, input logic [31:0] b);
    if (f_zero(a) && f_zero(b)) f_lt = 1'b0;
    else if (a[31] != b[31])    f_lt = a[31];
    else if (!a[31])            f_lt = a[30:0] < b[30:0];
    else                        f_lt = a[30:0] > b[30:0];
  endfunction
  function automatic logic f_eq(input logic [31:0] a, input logic [31:0] b);
    f_eq = (f_zero(a) && f_zero(b)) || a == b;
  endfunction

  // FCLASS.S mask, RISC-V Table 29
  function automatic logic [9:0] f_class(input logic [31:0] x);
    logic n, s, fin, num;
    n   = x[31];
    fin = !f_nan(x) && !f_inf(x);
    num = fin && !f_zero(x) && !f_sub(x);
    s   = f_snan(x);
    f_class = {f_nan(x) && !s, s,
               f_inf(x) && !n, num && !n, f_sub(x) && !n, f_zero(x) && !n,
               f_zero(x) && n, f_sub(x) && n, num && n, f_inf(x) && n};
  endfunction

  // Exact binary32 encoding of an integer magnitude m <= 2^24 (no rounding needed)
  function automatic logic [30:0] f_from_mag(input logic [24:0] m);
    f_from_mag = 31'd0;
    for (int p = 0; p <= 24; p++)
      if (m[p]) f_from_mag = {8'(127 + p), 23'((m << (23 - p)) & 25'h7fffff)};
  endfunction

  // ---------------------------------------------------------------- request queue (in order, SR-004)
  typedef struct packed {
    fpu_pkg::op_e     op;
    logic [2:0]       rm;
    logic [31:0]      a, b, c;
    logic [TAG_W-1:0] tag;
  } req_t;

  wire in_take  = rst_ni && valid_i && ready_o;
  wire out_take = rst_ni && valid_o && ready_i;

  // Eight named slots, not an array: Yosys read back wrong values from an indexed array (tested 2026-12-31).
  req_t       s0, s1, s2, s3, s4, s5, s6, s7;
  logic [2:0] q_wp, q_rp;
  logic [3:0] q_cnt;

  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) begin
      q_wp <= '0; q_rp <= '0; q_cnt <= '0;
    end else begin
      if (in_take)  q_wp <= q_wp + 3'd1;
      if (out_take && q_cnt != 0) q_rp <= q_rp + 3'd1;
      q_cnt <= q_cnt + 4'(in_take) - 4'(out_take && q_cnt != 0);
    end

  req_t q_in;
  assign q_in = {op_i, rm_i, a_i, b_i, c_i, tag_i};
  always_ff @(posedge clk_i)
    if (in_take)
      case (q_wp)
        3'd0: s0 <= q_in;  3'd1: s1 <= q_in;  3'd2: s2 <= q_in;  3'd3: s3 <= q_in;
        3'd4: s4 <= q_in;  3'd5: s5 <= q_in;  3'd6: s6 <= q_in;  default: s7 <= q_in;
      endcase

  req_t h;
  always_comb
    case (q_rp)
      3'd0: h = s0;  3'd1: h = s1;  3'd2: h = s2;  3'd3: h = s3;
      3'd4: h = s4;  3'd5: h = s5;  3'd6: h = s6;  default: h = s7;
    endcase

  // ---------------------------------------------------------------- history for reset, stall and latency
  logic rst_q;                                       // 0 during reset and at the first edge after it
  logic stall_q;                                     // valid_o && !ready_i at the previous edge
  logic [31:0] res_q; logic [4:0] flg_q; logic [TAG_W-1:0] tag_q;
  logic       lat_live, lat_div;                     // an operation issued into an empty unit, ready_i held 1
  logic [5:0] lat_cnt;                               // edges since it was taken

  always_ff @(posedge clk_i or negedge rst_ni)
    if (!rst_ni) begin
      rst_q <= 1'b0; stall_q <= 1'b0; lat_live <= 1'b0; lat_div <= 1'b0; lat_cnt <= '0;
      res_q <= '0; flg_q <= '0; tag_q <= '0;
    end else begin
      rst_q   <= 1'b1;
      stall_q <= valid_o && !ready_i;
      res_q   <= result_o; flg_q <= flags_o; tag_q <= tag_o;
      if (in_take && q_cnt == 0 && ready_i) begin
        lat_live <= 1'b1; lat_div <= (op_i == fpu_pkg::OP_DIV || op_i == fpu_pkg::OP_SQRT); lat_cnt <= 6'd1;
      end else if (lat_live) begin
        if (valid_o || !ready_i) lat_live <= 1'b0;  // SR-007: ends at the first valid_o edge
        lat_cnt <= lat_cnt + 6'd1;
      end
    end

  // ---------------------------------------------------------------- reference results for the head request
  wire        a_nan = f_nan(h.a), b_nan = f_nan(h.b), c_nan = f_nan(h.c);
  wire        a_snan = f_snan(h.a), b_snan = f_snan(h.b), c_snan = f_snan(h.c);
  wire        a_inf = f_inf(h.a), b_inf = f_inf(h.b), c_inf = f_inf(h.c);
  wire        a_zero = f_zero(h.a), b_zero = f_zero(h.b);
  wire        is_fma = (h.op == fpu_pkg::OP_MADD || h.op == fpu_pkg::OP_MSUB || h.op == fpu_pkg::OP_NMSUB || h.op == fpu_pkg::OP_NMADD);
  wire        is_two = (h.op == fpu_pkg::OP_ADD || h.op == fpu_pkg::OP_SUB || h.op == fpu_pkg::OP_MUL || h.op == fpu_pkg::OP_DIV);
  wire        prod_neg = (h.a[31] ^ h.b[31]) ^ ((h.op == fpu_pkg::OP_NMSUB || h.op == fpu_pkg::OP_NMADD));
  wire        addend_neg = h.c[31] ^ ((h.op == fpu_pkg::OP_MSUB || h.op == fpu_pkg::OP_NMADD));
  wire        mul_inv = (a_zero && b_inf) || (a_inf && b_zero);
  wire [31:0] canon = fpu_pkg::CANONICAL_NAN;

  // ---------------------------------------------------------------- integrated behaviors
  // F-RST-001 (SR-003): no result while in reset or at the first edge after it.
  wire ok_reset = rst_q || !valid_o;

  // F-HS-001: a stalled result stays valid and does not change until it is taken.
  wire ok_stable = !(rst_ni && rst_q && stall_q) ||
                   (valid_o && result_o == res_q && flags_o == flg_q && tag_o == tag_q);

  // F-ORD-001 (SR-004): every result belongs to the oldest open request, in order, exactly once,
  // with its tag, and the number of open requests never exceeds DEPTH.
  wire ok_order = !rst_ni ||
                  ((!out_take || (q_cnt != 0 && tag_o == h.tag)) &&
                   !(in_take && !out_take && q_cnt == DEPTH) && q_cnt <= DEPTH);

  // F-LAT-001 / F-LAT-002 (SR-007): issued into an empty unit with ready_i held at 1, the result is
  // taken exactly LAT edges later, or between LAT and LAT_MAX edges for fdiv.s and fsqrt.s.
  wire ok_latency = !(rst_ni && lat_live) ||
                    (valid_o ? (lat_div ? (lat_cnt >= LAT && lat_cnt <= LAT_MAX) : lat_cnt == LAT)
                              : (lat_cnt < (lat_div ? LAT_MAX : LAT)));

  // F-SGN-001, RISC-V 20.7: sign injection keeps bits 30:0 of rs1, sets no flag, keeps NaN payloads.
  wire sgn_bit = h.op == fpu_pkg::OP_SGNJ ? h.b[31] : h.op == fpu_pkg::OP_SGNJN ? !h.b[31] : h.a[31] ^ h.b[31];
  wire ok_sgnj = !(out_take && (h.op == fpu_pkg::OP_SGNJ || h.op == fpu_pkg::OP_SGNJN || h.op == fpu_pkg::OP_SGNJX)) ||
                 (result_o == {sgn_bit, h.a[30:0]} && flags_o == F_NONE);

  // F-CLS-001, RISC-V 20.9 and Table 29: exactly one mask bit, no flag.
  wire ok_class = !(out_take && h.op == fpu_pkg::OP_CLASS) ||
                  (result_o == {22'd0, f_class(h.a)} && flags_o == F_NONE);

  // F-CMP-001, RISC-V 20.8: result 0 if either is NaN; FEQ raises NV only for a signaling NaN,
  // FLT and FLE for any NaN.
  wire cmp_nan = a_nan || b_nan;
  wire cmp_val = h.op == fpu_pkg::OP_EQ ? f_eq(h.a, h.b)
               : h.op == fpu_pkg::OP_LT ? f_lt(h.a, h.b) : (f_lt(h.a, h.b) || f_eq(h.a, h.b));
  wire cmp_nv  = h.op == fpu_pkg::OP_EQ ? (a_snan || b_snan) : cmp_nan;
  wire ok_compare = !(out_take && (h.op == fpu_pkg::OP_EQ || h.op == fpu_pkg::OP_LT || h.op == fpu_pkg::OP_LE)) ||
                    (result_o == {31'd0, !cmp_nan && cmp_val} && flags_o == (cmp_nv ? F_NV : F_NONE));

  // F-MNX-001, RISC-V 20.6: minimumNumber / maximumNumber; -0 < +0; both NaN gives the canonical NaN,
  // one NaN gives the other operand; a signaling NaN raises NV.
  wire a_less = (f_zero(h.a) && f_zero(h.b)) ? (h.a[31] && !h.b[31]) : f_lt(h.a, h.b);
  wire [31:0] mnx_ref = (a_nan && b_nan) ? canon : a_nan ? h.b : b_nan ? h.a
                      : (h.op == fpu_pkg::OP_MIN) == a_less ? h.a : h.b;
  wire ok_minmax = !(out_take && (h.op == fpu_pkg::OP_MIN || h.op == fpu_pkg::OP_MAX)) ||
                   (result_o == mnx_ref && flags_o == ((a_snan || b_snan) ? F_NV : F_NONE));

  // F-NAN-001, RISC-V 20.3 and 20.6: an arithmetic result with a NaN operand is the canonical NaN;
  // NV only for a signaling NaN, or for an FMA whose product is 0 x inf even when rs3 is a quiet NaN.
  wire nan_in = h.op == fpu_pkg::OP_SQRT ? a_nan : is_two ? (a_nan || b_nan) : is_fma ? (a_nan || b_nan || c_nan) : 1'b0;
  wire nan_nv = h.op == fpu_pkg::OP_SQRT ? a_snan : is_two ? (a_snan || b_snan)
              : (a_snan || b_snan || c_snan || mul_inv);
  wire ok_nan = !(out_take && nan_in) || (result_o == canon && flags_o == (nan_nv ? F_NV : F_NONE));

  // F-INV-001, RISC-V 20.6 / IEEE 754 invalid operations without a NaN operand: inf - inf, 0 x inf,
  // 0/0, inf/inf, sqrt of a negative nonzero value, FMA with 0 x inf or with inf - inf after the product.
  wire inv = h.op == fpu_pkg::OP_ADD  ? (a_inf && b_inf && h.a[31] != h.b[31])
           : h.op == fpu_pkg::OP_SUB  ? (a_inf && b_inf && h.a[31] == h.b[31])
           : h.op == fpu_pkg::OP_MUL  ? mul_inv
           : h.op == fpu_pkg::OP_DIV  ? ((a_zero && b_zero) || (a_inf && b_inf))
           : h.op == fpu_pkg::OP_SQRT ? (h.a[31] && !a_zero)
           : is_fma          ? (mul_inv || ((a_inf || b_inf) && c_inf && prod_neg != addend_neg))
           : 1'b0;
  wire ok_invalid = !(out_take && !nan_in && inv) || (result_o == canon && flags_o == F_NV);

  // F-DZ-001, RISC-V 20.6 / IEEE 754 7.3: finite nonzero / zero gives a signed infinity and only DZ.
  wire ok_divzero = !(out_take && h.op == fpu_pkg::OP_DIV && !a_nan && !a_inf && !a_zero && b_zero) ||
                    (result_o == {h.a[31] ^ h.b[31], 8'hff, 23'd0} && flags_o == F_DZ);

  // F-CVT-001, RISC-V 20.7 and Table 28: NaN, infinities and inputs outside the range independent of
  // rounding give the clipped value and only NV. -0 gives 0 with no flag.
  wire [7:0] ae = h.a[30:23];
  wire w_big_pos = !h.a[31] && (a_nan || ae >= 8'd158);                         // >= 2^31, or NaN / +inf
  wire w_big_neg =  h.a[31] && !a_nan && (ae > 8'd158 || (ae == 8'd158 && h.a[22:0] != 0)); // < -2^31
  wire u_big_pos = !h.a[31] && (a_nan || ae >= 8'd159);                         // >= 2^32, or NaN / +inf
  wire u_neg_one =  h.a[31] && !a_nan && ae >= 8'd127;                          // <= -1, or -inf
  wire ok_cvt_f2i = !(out_take && (h.op == fpu_pkg::OP_F2I || h.op == fpu_pkg::OP_F2U)) ||
       (h.op == fpu_pkg::OP_F2I ? (w_big_pos ? (result_o == 32'h7fff_ffff && flags_o == F_NV)
                        : w_big_neg ? (result_o == 32'h8000_0000 && flags_o == F_NV)
                        : a_nan || !(a_zero && h.a[31]) || (result_o == 32'd0 && flags_o == F_NONE))
                       : (u_big_pos ? (result_o == 32'hffff_ffff && flags_o == F_NV)
                        : u_neg_one ? (result_o == 32'd0 && flags_o == F_NV)
                        : !(a_zero && h.a[31]) || (result_o == 32'd0 && flags_o == F_NONE)));

  // F-CVT-002, RISC-V 20.7: an integer of magnitude at most 2^24 converts exactly, with no flag.
  wire        i_neg = h.op == fpu_pkg::OP_I2F && h.a[31];
  wire [31:0] i_mag = i_neg ? -h.a : h.a;
  wire ok_cvt_i2f = !(out_take && (h.op == fpu_pkg::OP_I2F || h.op == fpu_pkg::OP_U2F) && i_mag <= 32'h0100_0000) ||
                    (result_o == {i_neg, f_from_mag(i_mag[24:0])} && flags_o == F_NONE);

  // ---------------------------------------------------------------- environment (README, Interface)
  wire env_rm = !valid_i || rm_i <= 3'b100;          // SR-001, README line 67
  wire env_op = !valid_i || op_i <= fpu_pkg::OP_NMADD;        // SR-002, op_i is an op_e value

`ifndef FV_SBY
  // ================================================================ Q3AFORMAL layer (concurrent SVA)
  am_fpu_rm_legal: assume property (@(posedge clk_i) env_rm);
  am_fpu_op_legal: assume property (@(posedge clk_i) env_op);

  as_fpu_reset:    assert property (@(posedge clk_i) ok_reset);
  as_fpu_stable:   assert property (@(posedge clk_i) ok_stable);
  as_fpu_order:    assert property (@(posedge clk_i) ok_order);
  as_fpu_latency:  assert property (@(posedge clk_i) ok_latency);
  as_fpu_sgnj:     assert property (@(posedge clk_i) ok_sgnj);
  as_fpu_class:    assert property (@(posedge clk_i) ok_class);
  as_fpu_compare:  assert property (@(posedge clk_i) ok_compare);
  as_fpu_minmax:   assert property (@(posedge clk_i) ok_minmax);
  as_fpu_nan:      assert property (@(posedge clk_i) ok_nan);
  as_fpu_invalid:  assert property (@(posedge clk_i) ok_invalid);
  as_fpu_divzero:  assert property (@(posedge clk_i) ok_divzero);
  as_fpu_cvt_f2i:  assert property (@(posedge clk_i) ok_cvt_f2i);
  as_fpu_cvt_i2f:  assert property (@(posedge clk_i) ok_cvt_i2f);

  c_fpu_reset:     cover property (@(posedge clk_i) !rst_q && rst_ni);
  c_fpu_stable:    cover property (@(posedge clk_i) rst_q && stall_q && valid_o);
  c_fpu_order:     cover property (@(posedge clk_i) out_take && q_cnt >= 4'd2);
  c_fpu_latency:   cover property (@(posedge clk_i) lat_live && out_take && !lat_div);
  c_fpu_lat_div:   cover property (@(posedge clk_i) lat_live && out_take && lat_div);
  c_fpu_sgnj:      cover property (@(posedge clk_i) out_take && h.op == fpu_pkg::OP_SGNJX && a_nan);
  c_fpu_class:     cover property (@(posedge clk_i) out_take && h.op == fpu_pkg::OP_CLASS && f_sub(h.a));
  c_fpu_compare:   cover property (@(posedge clk_i) out_take && h.op == fpu_pkg::OP_EQ && a_snan);
  c_fpu_minmax:    cover property (@(posedge clk_i) out_take && h.op == fpu_pkg::OP_MIN && f_zero(h.a) && f_zero(h.b) && h.a[31] != h.b[31]);
  c_fpu_nan:       cover property (@(posedge clk_i) out_take && is_fma && c_nan && mul_inv);
  c_fpu_invalid:   cover property (@(posedge clk_i) out_take && h.op == fpu_pkg::OP_SQRT && inv);
  c_fpu_divzero:   cover property (@(posedge clk_i) out_take && h.op == fpu_pkg::OP_DIV && b_zero && !a_zero && !a_nan && !a_inf);
  c_fpu_cvt_f2i:   cover property (@(posedge clk_i) out_take && h.op == fpu_pkg::OP_F2I && w_big_neg);
  c_fpu_cvt_i2f:   cover property (@(posedge clk_i) out_take && h.op == fpu_pkg::OP_I2F && i_neg && i_mag == 32'h0100_0000);
`else
  // ================================================================ SymbiYosys layer (immediate)
  logic f_pv = 1'b0;                                 // past-valid: $past and history exist
  always @(posedge clk_i) f_pv <= 1'b1;
  always @(posedge clk_i) if (!f_pv) assume (!rst_ni); // start in reset (reset policy, plan section 5)

  always @(posedge clk_i) begin
    am_fpu_rm_legal: assume (env_rm);
    am_fpu_op_legal: assume (env_op);
    if (f_pv) begin
      as_fpu_reset:   assert (ok_reset);
      as_fpu_stable:  assert (ok_stable);
      as_fpu_order:   assert (ok_order);
      as_fpu_latency: assert (ok_latency);
      as_fpu_sgnj:    assert (ok_sgnj);
      as_fpu_class:   assert (ok_class);
      as_fpu_compare: assert (ok_compare);
      as_fpu_minmax:  assert (ok_minmax);
      as_fpu_nan:     assert (ok_nan);
      as_fpu_invalid: assert (ok_invalid);
      as_fpu_divzero: assert (ok_divzero);
      as_fpu_cvt_f2i: assert (ok_cvt_f2i);
      as_fpu_cvt_i2f: assert (ok_cvt_i2f);

      c_fpu_reset:    cover (!rst_q && rst_ni);
      c_fpu_stable:   cover (rst_q && stall_q && valid_o);
      c_fpu_order:    cover (out_take && q_cnt >= 4'd2);
      c_fpu_latency:  cover (lat_live && out_take && !lat_div);
      c_fpu_lat_div:  cover (lat_live && out_take && lat_div);
      c_fpu_sgnj:     cover (out_take && h.op == fpu_pkg::OP_SGNJX && a_nan);
      c_fpu_class:    cover (out_take && h.op == fpu_pkg::OP_CLASS && f_sub(h.a));
      c_fpu_compare:  cover (out_take && h.op == fpu_pkg::OP_EQ && a_snan);
      c_fpu_minmax:   cover (out_take && h.op == fpu_pkg::OP_MIN && f_zero(h.a) && f_zero(h.b) && h.a[31] != h.b[31]);
      c_fpu_nan:      cover (out_take && is_fma && c_nan && mul_inv);
      c_fpu_invalid:  cover (out_take && h.op == fpu_pkg::OP_SQRT && inv);
      c_fpu_divzero:  cover (out_take && h.op == fpu_pkg::OP_DIV && b_zero && !a_zero && !a_nan && !a_inf);
      c_fpu_cvt_f2i:  cover (out_take && h.op == fpu_pkg::OP_F2I && w_big_neg);
      c_fpu_cvt_i2f:  cover (out_take && h.op == fpu_pkg::OP_I2F && i_neg && i_mag == 32'h0100_0000);
    end
  end
`endif
endmodule

`ifndef FV_SBY
bind rv32f_fpu rv32f_fpu_fv_mon #(.TAG_W(TAG_W)) u_fv_mon (
  .clk_i(clk_i), .rst_ni(rst_ni), .valid_i(valid_i), .ready_o(ready_o), .op_i(op_i), .rm_i(rm_i), .a_i(a_i), .b_i(b_i), .c_i(c_i), .tag_i(tag_i), .valid_o(valid_o), .ready_i(ready_i), .result_o(result_o), .flags_o(flags_o), .tag_o(tag_o));
`else
// Yosys has no bind: a wrapper puts the design and the checker side by side.
module rv32f_fpu_fv_top #(parameter int TAG_W = 5) (
  input wire logic             clk_i, rst_ni, valid_i, ready_i,
  input wire fpu_pkg::op_e     op_i,
  input wire logic [2:0]       rm_i,
  input wire logic [31:0]      a_i, b_i, c_i,
  input wire logic [TAG_W-1:0] tag_i
);
  logic ready_o, valid_o; logic [31:0] result_o; fpu_pkg::flags_t flags_o; logic [TAG_W-1:0] tag_o;
  rv32f_fpu        #(.TAG_W(TAG_W)) u_dut (.*);
  rv32f_fpu_fv_mon #(.TAG_W(TAG_W)) u_mon (.*);
endmodule
`endif

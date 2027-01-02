// Scan-chain test on the post-scan gate netlist (sky130 functional cell models).
// 1. Shift test: with scan_enable_0 = 1 and rst_ni = 1, every bit shifted into scan_in_k must come out
//    of scan_out_k exactly L cycles later (L = chain length from reports/scan.rpt).
//    Three patterns back to back: 0011 repeating, a single walking 1, seeded random.
// 2. Capture test: one cycle with scan_enable_0 = 0 (functional inputs at 0), then shift out:
//    no X may come out, so every flop captured a known value.
// +inject_error flips one expected bit; the test must then FAIL (checks the checker).
`timescale 1ns / 1ps
module tb_scan_chain;
  localparam int L = 344;            // per chain, reports/scan.rpt
  localparam int NPAT = 3;
  localparam int T = 100;            // 10 MHz shift clock, as in constraints/shift.sdc

  logic clk = 0, rst_ni = 1, se = 0;
  logic [1:0] si = '0;
  wire  [1:0] so;
  wire        ready_o, valid_o;
  wire [31:0] result_o;
  wire [4:0]  flags_o, tag_o;

  rv32f_fpu dut (
    .clk_i(clk), .rst_ni, .valid_i(1'b0), .ready_o, .op_i(5'd0), .rm_i(3'd0),
    .a_i(32'd0), .b_i(32'd0), .c_i(32'd0), .tag_i(5'd0),
    .valid_o, .ready_i(1'b1), .result_o, .flags_o, .tag_o,
    .scan_enable_0(se), .scan_in_0(si[0]), .scan_out_0(so[0]),
    .scan_in_1(si[1]), .scan_out_1(so[1]));

  always #(T/2) clk = ~clk;

  logic stim [2][NPAT*L];
  int errors = 0, checked = 0, xs = 0;
  bit inject;

  // Patterns 0 and 1; pattern 2 (random) comes from the LCG in the initial block.
  function automatic logic pat(int p, int i, int chain);
    if (p == 0) return ((i + chain) >> 1) & 1;   // 0011...
    return i == (chain ? L - 1 : 0);             // one 1, at the chain's first or last bit
  endfunction

  initial begin
    int seed;
    seed = 32'h5eed;
    inject = $test$plusargs("inject_error");
    for (int c = 0; c < 2; c++)
      for (int p = 0; p < NPAT; p++)
        for (int i = 0; i < L; i++) begin
          seed = seed * 1103515245 + 12345;
          stim[c][p*L+i] = (p == 2) ? seed[16] : pat(p, i, c);
        end

    // Shift test. Inputs change on the falling edge, outputs are sampled just before the rising edge.
    @(negedge clk) se = 1;
    for (int k = 0; k < NPAT*L + L; k++) begin
      for (int c = 0; c < 2; c++) si[c] = (k < NPAT*L) ? stim[c][k] : 1'b0;
      @(posedge clk);
      @(negedge clk);
      // After k+1 rising edges, scan_out shows the bit shifted in at cycle k+1-L.
      // Plain assignments: an initializer on a declaration here would run only once (static scope).
      if (k + 1 >= L) for (int c = 0; c < 2; c++) begin
        int j;
        logic exp;
        j = k + 1 - L;
        exp = stim[c][j] ^ (inject && c == 0 && j == 123);
        if (j < NPAT*L) begin
          checked++;
          if (so[c] !== exp) begin
            errors++;
            if (errors <= 10)
              $display("SHIFT MISMATCH chain %0d bit %0d: got %b exp %b", c, j, so[c], exp);
          end
        end
      end
    end
    $display("shift test: %0d bits checked on 2 chains of %0d, %0d mismatches", checked, L, errors);

    // Capture test: chains hold zeros after the flush above; capture one functional cycle, shift out.
    se = 0;
    @(posedge clk);
    @(negedge clk) se = 1;
    for (int k = 0; k < L; k++) begin
      for (int c = 0; c < 2; c++) if (so[c] !== 1'b0 && so[c] !== 1'b1) xs++;
      @(posedge clk);
      @(negedge clk);
    end
    $display("capture test: %0d X/Z bits shifted out of %0d", xs, 2*L);

    if (errors == 0 && xs == 0 && checked == 2*NPAT*L) $display("SCAN CHAIN TEST PASS");
    else $display("SCAN CHAIN TEST FAIL");
    $finish;
  end
endmodule

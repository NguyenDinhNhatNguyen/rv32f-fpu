// Shared types for the RV32F unit.
package fpu_pkg;

  typedef enum logic [4:0] {
    OP_ADD   = 5'd0,
    OP_SUB   = 5'd1,
    OP_MUL   = 5'd2,
    OP_SGNJ  = 5'd3,
    OP_SGNJN = 5'd4,
    OP_SGNJX = 5'd5,
    OP_MIN   = 5'd6,
    OP_MAX   = 5'd7,
    OP_EQ    = 5'd8,
    OP_LT    = 5'd9,
    OP_LE    = 5'd10,
    OP_CLASS = 5'd11,
    OP_F2I   = 5'd12,  // FCVT.W.S
    OP_F2U   = 5'd13,  // FCVT.WU.S
    OP_I2F   = 5'd14,  // FCVT.S.W
    OP_U2F   = 5'd15,  // FCVT.S.WU
    OP_DIV   = 5'd16,
    OP_SQRT  = 5'd17
  } op_e;

  // Same encoding as the rm field of the instruction. The core resolves DYN (3'b111)
  // from frm and traps on the reserved values before issuing.
  localparam logic [2:0] RNE = 3'b000;
  localparam logic [2:0] RTZ = 3'b001;
  localparam logic [2:0] RDN = 3'b010;
  localparam logic [2:0] RUP = 3'b011;
  localparam logic [2:0] RMM = 3'b100;

  // Same bit order as fflags.
  typedef struct packed {
    logic nv;
    logic dz;
    logic of;
    logic uf;
    logic nx;
  } flags_t;

  localparam logic [31:0] CANONICAL_NAN = 32'h7fc0_0000;

endpackage

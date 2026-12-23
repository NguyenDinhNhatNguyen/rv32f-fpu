// Self-checking testbench for rv32f_fpu.
//
//   tb_fpu vec <op> <rm> [seed]   vectors from testfloat_gen on stdin
//   tb_fpu rand <count> [seed]    random mix of all operations, SoftFloat as reference
//   tb_fpu sqrtall <rm>           square root of every significand with both exponent parities
//   tb_fpu latency                one operation at a time, prints the cycles each one takes
//
// All modes but latency stall input and output at random and check result, flags, tag, order, and that a
// stalled output does not change.
#include "Vrv32f_fpu.h"
#include "verilated.h"
extern "C" {
#include "softfloat.h"
}
#include <algorithm>
#include <cinttypes>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <random>
#include <string>
#include <vector>

enum Op { ADD, SUB, MUL, SGNJ, SGNJN, SGNJX, MIN, MAX, EQ, LT, LE, CLASS, F2I, F2U, I2F, U2F, DIV, SQRT, MADD, MSUB, NMSUB, NMADD, NUM_OPS };
static const char *op_name[NUM_OPS] = {"add", "sub", "mul", "sgnj", "sgnjn", "sgnjx", "min", "max",
                                       "eq",  "lt",  "le",  "class", "f2i", "f2u", "i2f", "u2f", "div", "sqrt",
                                       "madd", "msub", "nmsub", "nmadd"};
static bool is_fma(int op) { return op >= MADD; }
static const char *rm_name[5] = {"rne", "rtz", "rdn", "rup", "rmm"};
static const uint_fast8_t sf_rm[5] = {softfloat_round_near_even, softfloat_round_minMag, softfloat_round_min,
                                      softfloat_round_max, softfloat_round_near_maxMag};

struct Item {
  int op, rm;
  uint32_t a, b, c, res;
  uint8_t flags, tag;
};

static bool is_nan(uint32_t x) { return (x & 0x7fffffff) > 0x7f800000; }
static bool is_snan(uint32_t x) { return is_nan(x) && !(x & 0x400000); }

// Operand classes in FCLASS order: bit position in the FCLASS result.
static int fclass(uint32_t x) {
  bool s = x >> 31;
  uint32_t e = (x >> 23) & 0xff, f = x & 0x7fffff;
  if (is_nan(x)) return is_snan(x) ? 8 : 9;
  if (e == 255) return s ? 0 : 7;
  if (e) return s ? 1 : 6;
  if (f) return s ? 2 : 5;
  return s ? 3 : 4;
}

static void reference(Item &t) {
  softfloat_roundingMode = sf_rm[t.rm];
  softfloat_detectTininess = softfloat_tininess_afterRounding;
  softfloat_exceptionFlags = 0;
  float32_t a{t.a}, b{t.b};
  switch (t.op) {
    case ADD: t.res = f32_add(a, b).v; break;
    case SUB: t.res = f32_sub(a, b).v; break;
    case MUL: t.res = f32_mul(a, b).v; break;
    case DIV: t.res = f32_div(a, b).v; break;
    case SQRT: t.res = f32_sqrt(a).v; break;
    case MADD: t.res = f32_mulAdd(a, b, {t.c}).v; break;
    case MSUB: t.res = f32_mulAdd(a, b, {t.c ^ 0x80000000}).v; break;
    case NMSUB: t.res = f32_mulAdd({t.a ^ 0x80000000}, b, {t.c}).v; break;
    case NMADD: t.res = f32_mulAdd({t.a ^ 0x80000000}, b, {t.c ^ 0x80000000}).v; break;
    case SGNJ: t.res = (t.a & 0x7fffffff) | (t.b & 0x80000000); break;
    case SGNJN: t.res = (t.a & 0x7fffffff) | (~t.b & 0x80000000); break;
    case SGNJX: t.res = t.a ^ (t.b & 0x80000000); break;
    case MIN:
    case MAX: {
      bool less = f32_lt_quiet(a, b) || (f32_eq(a, b) && (t.a >> 31));  // -0 below +0
      softfloat_exceptionFlags = (is_snan(t.a) || is_snan(t.b)) ? 16 : 0;
      if (is_nan(t.a) && is_nan(t.b)) t.res = 0x7fc00000;
      else if (is_nan(t.a)) t.res = t.b;
      else if (is_nan(t.b)) t.res = t.a;
      else t.res = (less == (t.op == MIN)) ? t.a : t.b;
      break;
    }
    case EQ: t.res = f32_eq(a, b); break;
    case LT: t.res = f32_lt(a, b); break;
    case LE: t.res = f32_le(a, b); break;
    case CLASS: t.res = 1u << fclass(t.a); break;
    case F2I: t.res = (uint32_t)f32_to_i32(a, sf_rm[t.rm], true); break;
    case F2U: t.res = (uint32_t)f32_to_ui32(a, sf_rm[t.rm], true); break;
    case I2F: t.res = i32_to_f32((int32_t)t.a).v; break;
    case U2F: t.res = ui32_to_f32(t.a).v; break;
  }
  t.flags = softfloat_exceptionFlags;
}

static std::mt19937 rng;

static uint32_t rand_float() {
  static const uint32_t corner[] = {0x00000000, 0x00000001, 0x007fffff, 0x00800000, 0x00800001, 0x3effffff,
                                    0x3f000000, 0x3f7fffff, 0x3f800000, 0x3f800001, 0x4effffff, 0x4f000000,
                                    0x4f7fffff, 0x4f800000, 0x7f7fffff, 0x7f800000, 0x7f800001, 0x7fc00000};
  uint32_t r = rng(), s = rng() & 0x80000000;
  switch (rng() % 8) {
    case 0: return s | corner[r % (sizeof corner / sizeof *corner)];
    case 1: return s | (r & 0x7fffff);                                   // subnormal
    case 2: return s | ((120 + r % 45) << 23) | (rng() & 0x7fffff);      // around the integer range
    case 3: return s | ((r % 255) << 23) | ((0x7fffff << (rng() % 24)) & 0x7fffff);  // runs of ones
    case 4: return s | ((r & 1) ? 0x7f800000 : 0) | (rng() & 0x7fffff);  // NaN or subnormal
    default: return s | (r & 0x7fffffff);
  }
}

// A value of a given FCLASS class.
static uint32_t rand_of_class(int c) {
  uint32_t f = 1 + rng() % 0x3fffff;  // non-zero, quiet bit clear
  uint32_t e = 1 + rng() % 254;
  static const uint32_t sign[10] = {1, 1, 1, 1, 0, 0, 0, 0, 0, 0};
  uint32_t s = (c >= 8 ? rng() & 1 : sign[c]) << 31;
  switch (c) {
    case 0: case 7: return s | 0x7f800000;
    case 1: case 6: return s | (e << 23) | f;
    case 2: case 5: return s | f;
    case 3: case 4: return s;
    case 8: return s | 0x7f800000 | f;
    default: return s | 0x7fc00000 | f;
  }
}

static Item random_item() {
  Item t{};
  t.op = rng() % NUM_OPS;
  t.rm = rng() % 5;
  t.a = rand_float();
  t.b = rand_float();
  t.c = rand_float();
  uint32_t near = rng() % 8;
  if (near == 0) t.b = t.a ^ (rng() & 0x80000003);  // cancellation
  if (near == 1 && t.op == MUL) {                   // product close to the subnormal boundary
    uint32_t ea = 1 + rng() % 126;
    t.a = (t.a & 0x807fffff) | (ea << 23);
    t.b = (t.b & 0x807fffff) | ((127 - ea + rng() % 3) << 23);
  }
  if (near == 2) {  // every pair of classes equally often
    t.a = rand_of_class(rng() % 10);
    t.b = rand_of_class(rng() % 10);
    t.c = rand_of_class(rng() % 10);
  }
  if (is_fma(t.op) && (near == 3 || near == 4)) {  // addend close to the product
    softfloat_roundingMode = softfloat_round_near_even;
    uint32_t p = f32_mul({t.a}, {t.b}).v;
    if (near == 3) t.c = p ^ (rng() & 0x80000000) ^ (rng() & 3);          // cancellation
    else t.c = (rng() & 0x807fffff) | ((((p >> 23) + rng() % 64 - 32) & 0xff) << 23);  // overlap
  }
  if (t.op == I2F || t.op == U2F) t.a = (rng() & 1) ? rng() >> (rng() % 32) : -(rng() >> (rng() % 32));
  reference(t);
  return t;
}

static int vec_op = -1, vec_rm = 0;

static bool read_vector(Item &t) {
  char line[128];
  if (!fgets(line, sizeof line, stdin)) return false;
  t = Item{};
  t.op = vec_op;
  t.rm = vec_rm;
  unsigned flags;
  bool unary = vec_op == F2I || vec_op == F2U || vec_op == I2F || vec_op == U2F || vec_op == SQRT;
  int n = is_fma(vec_op) ? sscanf(line, "%x %x %x %x %x", &t.a, &t.b, &t.c, &t.res, &flags) - 1
          : unary ? sscanf(line, "%x %x %x", &t.a, &t.res, &flags)
                : sscanf(line, "%x %x %x %x", &t.a, &t.b, &t.res, &flags);
  if (n != (unary ? 3 : 4)) {
    fprintf(stderr, "bad vector: %s", line);
    exit(2);
  }
  t.flags = flags;
  return true;
}

int main(int argc, char **argv) {
  uint64_t count = 0;
  bool latency_mode = false, sqrt_mode = false;
  bool random_mode = argc >= 3 && !strcmp(argv[1], "rand");
  if (random_mode) {
    count = strtoull(argv[2], nullptr, 0);
    rng.seed(argc > 3 ? atoi(argv[3]) : 1);
  } else if (argc >= 2 && !strcmp(argv[1], "latency")) {
    random_mode = latency_mode = true;
    count = 1000000;
  } else if (argc >= 3 && !strcmp(argv[1], "sqrtall")) {
    sqrt_mode = true;
    count = 1u << 24;
    vec_op = SQRT;
    vec_rm = -1;
    for (int i = 0; i < 5; i++) if (!strcmp(argv[2], rm_name[i])) vec_rm = i;
    if (vec_rm < 0) { fprintf(stderr, "unknown rounding mode\n"); return 2; }
  } else if (argc >= 4 && !strcmp(argv[1], "vec")) {
    for (int i = 0; i < NUM_OPS; i++) if (!strcmp(argv[2], op_name[i])) vec_op = i;
    vec_rm = -1;
    for (int i = 0; i < 5; i++) if (!strcmp(argv[3], rm_name[i])) vec_rm = i;
    if (vec_op < 0 || vec_rm < 0) { fprintf(stderr, "unknown op or rounding mode\n"); return 2; }
    rng.seed(argc > 4 ? atoi(argv[4]) : 1);
  } else {
    fprintf(stderr, "usage: tb_fpu vec <op> <rm> [seed] | rand <count> [seed] | sqrtall <rm> | latency\n");
    return 2;
  }

  Vrv32f_fpu dut;
  dut.clk_i = 0;
  dut.rst_ni = 0;
  dut.valid_i = 0;
  dut.ready_i = 0;
  dut.eval();
  dut.clk_i = 1;
  dut.eval();
  dut.clk_i = 0;
  dut.rst_ni = 1;
  dut.eval();

  std::deque<Item> queue;
  std::vector<bool> cov_rm(NUM_OPS * 5), cov_class(NUM_OPS * 1000);
  Item next{};
  bool have = false, done = false, stalled = false;
  uint32_t held_res = 0, held_flags = 0, held_tag = 0;
  uint64_t sent = 0, checked = 0, errors = 0, idle = 0;
  uint64_t cycle = 0, fired_at = 0, lat_min[NUM_OPS], lat_max[NUM_OPS] = {};
  std::fill(lat_min, lat_min + NUM_OPS, UINT64_MAX);
  uint8_t tag = 0;
  int in_rate = 8, out_rate = 8;

  while (!(done && queue.empty()) && errors < 10) {
    if (!have && !done) {
      if ((random_mode || sqrt_mode) ? sent < count : true) {
        if (random_mode) { next = random_item(); have = true; }
        else if (sqrt_mode) {
          next = Item{};
          next.op = SQRT;
          next.rm = vec_rm;
          next.a = 0x3f800000 + (uint32_t)sent;  // [1, 4)
          reference(next);
          have = true;
        }
        else have = read_vector(next);
      }
      if (!have) done = true;
      else next.tag = tag++ & 31;
    }
    if (rng() % 256 == 0) {  // change the traffic pattern now and then, 8 = never stall
      in_rate = 1 + rng() % 8;
      out_rate = 1 + rng() % 8;
    }
    if (latency_mode) in_rate = out_rate = 8;
    // Once valid is high it stays high until the transfer.
    if (!dut.valid_i) dut.valid_i = have && !(latency_mode && !queue.empty()) && (int)(rng() % 8) < in_rate;
    dut.op_i = next.op;
    dut.rm_i = next.rm;
    dut.a_i = next.a;
    dut.b_i = next.b;
    dut.c_i = next.c;
    dut.tag_i = next.tag;
    dut.ready_i = (int)(rng() % 8) < out_rate;
    dut.eval();

    if (stalled && (!dut.valid_o || dut.result_o != held_res || dut.flags_o != held_flags || dut.tag_o != held_tag)) {
      printf("FAIL output changed while stalled\n");
      errors++;
    }
    stalled = dut.valid_o && !dut.ready_i;
    held_res = dut.result_o;
    held_flags = dut.flags_o;
    held_tag = dut.tag_o;

    if (dut.valid_o && dut.ready_i) {
      idle = 0;
      if (queue.empty()) {
        printf("FAIL result without a request\n");
        errors++;
      } else {
        Item t = queue.front();
        queue.pop_front();
        checked++;
        uint64_t took = cycle - fired_at;
        if (took < lat_min[t.op]) lat_min[t.op] = took;
        if (took > lat_max[t.op]) lat_max[t.op] = took;
        if (dut.result_o != t.res || dut.flags_o != t.flags || dut.tag_o != t.tag) {
          printf("FAIL %s.%s a=%08x b=%08x c=%08x got %08x/%02x tag %d, expected %08x/%02x tag %d\n", op_name[t.op],
                 rm_name[t.rm], t.a, t.b, t.c, dut.result_o, dut.flags_o, dut.tag_o, t.res, t.flags, t.tag);
          errors++;
        }
      }
    } else if (++idle > 1000) {
      printf("FAIL no result for 1000 cycles\n");
      errors++;
      break;
    }

    bool fire = dut.valid_i && dut.ready_o;
    if (fire) {
      queue.push_back(next);
      fired_at = cycle;
      cov_rm[next.op * 5 + next.rm] = true;
      cov_class[next.op * 1000 + (is_fma(next.op) ? fclass(next.c) * 100 : 0) + fclass(next.a) * 10 + fclass(next.b)] = true;
      sent++;
      have = false;
    }
    cycle++;
    dut.clk_i = 1;
    dut.eval();
    dut.clk_i = 0;
    if (fire) dut.valid_i = 0;
    dut.eval();
  }

  // Every operation with every rounding mode, and every combination of operand classes. Integer
  // sources (i2f, u2f) have no operand classes.
  if (random_mode && count >= 3000000 && !errors) {
    size_t rms = 0, two = 0, three = 0;
    for (bool c : cov_rm) rms += c;
    for (int i = 0; i < NUM_OPS * 1000; i++) {
      int op = i / 1000;
      if (op != I2F && op != U2F) (is_fma(op) ? three : two) += cov_class[i];
    }
    printf("coverage: op x rm %zu/110, classes of a x b %zu/1600, fused a x b x c %zu/4000\n", rms, two, three);
    if (rms != 110 || two != 1600 || three != 4000) { printf("FAIL coverage hole\n"); errors++; }
  }
  if (checked == 0) { printf("FAIL nothing was checked\n"); errors++; }
  if (latency_mode)
    for (int i = 0; i < NUM_OPS; i++) printf("latency %-6s %" PRIu64 " to %" PRIu64 " cycles\n", op_name[i], lat_min[i], lat_max[i]);
  std::string name = random_mode ? "rand" : std::string(op_name[vec_op]) + "." + rm_name[vec_rm];
  printf("%s %-10s %" PRIu64 " checked\n", errors ? "FAIL" : "PASS", name.c_str(), checked);
  dut.final();
  return errors ? 1 : 0;
}

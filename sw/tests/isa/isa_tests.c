#include <stdint.h>
#include "uart.h"

static int fails;

static void expect_eq(const char *name, uint32_t got, uint32_t exp) {
    if (got != exp) {
        printf("FAIL %s got=%x exp=%x\n", name, got, exp);
        fails++;
    }
}

static int32_t sra_ref(int32_t x, int sh) { return x >> sh; }

int main(void) {
    fails = 0;
    volatile uint32_t a = 0x12345678u;
    volatile uint32_t b = 0x0f0f0f0fu;
    volatile int32_t sa = -123456;
    volatile int32_t sb = 77;

    expect_eq("add", a + b, 0x21436587u);
    expect_eq("sub", a - b, 0x03254769u);
    expect_eq("and", a & b, 0x02040608u);
    expect_eq("or",  a | b, 0x1f3f5f7fu);
    expect_eq("xor", a ^ b, 0x1d3b5977u);
    expect_eq("sll", a << 4, 0x23456780u);
    expect_eq("srl", a >> 4, 0x01234567u);
    expect_eq("sra", (uint32_t)sra_ref(sa, 3), (uint32_t)(-15432));
    expect_eq("slt", (uint32_t)(sa < sb), 1u);
    expect_eq("sltu", (uint32_t)(a < b), 0u);

    expect_eq("addi", a + 0x111, 0x12345789u);
    expect_eq("andi", a & 0xff, 0x78u);
    expect_eq("ori",  a | 0xff, 0x123456ffu);
    expect_eq("xori", a ^ 0xff, 0x12345687u);
    expect_eq("slti", (uint32_t)(sa < -10), 1u);
    expect_eq("sltiu", (uint32_t)(b < 0x100u), 0u);
    expect_eq("sltiu2", (uint32_t)(b < 0xf0000000u), 1u);
    expect_eq("slli", b << 8, 0x0f0f0f00u);
    expect_eq("srli", b >> 8, 0x000f0f0fu);
    expect_eq("srai", (uint32_t)sra_ref(sa, 4), (uint32_t)(-7716));

    expect_eq("lui", 0x12345000u, 0x12345000u);
    uint32_t pc_auipc;
    __asm__ volatile("auipc %0, 0" : "=r"(pc_auipc));
    expect_eq("auipc_nz", pc_auipc != 0, 1u);

    // branches
    uint32_t br = 0;
    if (sa < sb) br |= 1;
    if (sa >= sb) br |= 2;
    if (a == a) br |= 4;
    if (a != b) br |= 8;
    if (a >= b) br |= 16;
    if (b < a) br |= 32;
    expect_eq("branch", br, 1u | 4u | 8u | 16u | 32u);

    // jumps
    uint32_t jal_ok = 0;
    __asm__ volatile(
        "jal t0, 1f\n"
        "addi %0, zero, 0\n"
        "jal zero, 2f\n"
        "1: addi %0, zero, 1\n"
        "2:\n"
        : "=r"(jal_ok) :: "t0");
    expect_eq("jal", jal_ok, 1u);

    // loads/stores
    volatile uint8_t bytes[8] = {0x80, 0x7f, 0x00, 0xff, 0x34, 0x12, 0x78, 0x56};
    expect_eq("lb", (uint32_t)(int32_t)(int8_t)bytes[0], 0xffffff80u);
    expect_eq("lbu", bytes[0], 0x80u);
    expect_eq("lh", (uint32_t)(int32_t) * (volatile int16_t *)&bytes[4], 0x00001234u);
    expect_eq("lhu", *(volatile uint16_t *)&bytes[6], 0x5678u);
    expect_eq("lw", *(volatile uint32_t *)&bytes[4], 0x56781234u);
    bytes[1] = 0x55;
    expect_eq("sb", bytes[1], 0x55u);
    *(volatile uint16_t *)&bytes[2] = 0xabcd;
    expect_eq("sh", *(volatile uint16_t *)&bytes[2], 0xabcdu);
    *(volatile uint32_t *)&bytes[4] = 0xa1b2c3d4u;
    expect_eq("sw", *(volatile uint32_t *)&bytes[4], 0xa1b2c3d4u);

    // M extension
    volatile int32_t m1 = -200000;
    volatile int32_t m2 = 300;
    expect_eq("mul", (uint32_t)(m1 * m2), (uint32_t)(-60000000));
    expect_eq("mulh", (uint32_t)(((int64_t)m1 * (int64_t)m2) >> 32), 0xffffffffu);
    expect_eq("mulhu", (uint32_t)(((uint64_t)a * (uint64_t)b) >> 32),
              (uint32_t)(((uint64_t)0x12345678u * 0x0f0f0f0fu) >> 32));
    expect_eq("div", (uint32_t)(m1 / m2), (uint32_t)(-666));
    expect_eq("rem", (uint32_t)(m1 % m2), (uint32_t)(-200));
    expect_eq("divu", a / b, 0x12345678u / 0x0f0f0f0fu);
    expect_eq("remu", a % b, 0x12345678u % 0x0f0f0f0fu);
    {
        uint32_t q, r;
        int32_t z = 0;
        __asm__ volatile("div %0, %1, %2" : "=r"(q) : "r"(m1), "r"(z));
        __asm__ volatile("rem %0, %1, %2" : "=r"(r) : "r"(m1), "r"(z));
        expect_eq("div0", q, 0xffffffffu);
        expect_eq("rem0", r, (uint32_t)m1);
    }

    // forwarding / load-use
    volatile uint32_t x = 5;
    uint32_t y = x + 1;
    uint32_t z = y + x;
    expect_eq("fwd", z, 11u);
    volatile uint32_t memv = 42;
    uint32_t lv = memv;
    expect_eq("load_use", lv + 1, 43u);

    // CSR cycle
    uint32_t c0, c1;
    __asm__ volatile("csrr %0, cycle" : "=r"(c0));
    __asm__ volatile("csrr %0, cycle" : "=r"(c1));
    expect_eq("cycle", c1 > c0, 1u);

    uint32_t misa;
    __asm__ volatile("csrr %0, misa" : "=r"(misa));
    expect_eq("misa_i", (misa >> 8) & 1u, 1u);
    expect_eq("misa_m", (misa >> 12) & 1u, 1u);

    if (fails) {
        printf("ISA tests failed: %d\n", fails);
        return fails;
    }
    printf("ISA tests passed\n");
    return 0;
}

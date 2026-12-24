#ifndef NNA_H
#define NNA_H

#include <stdint.h>

#define NNA_BASE 0x20000000u

#define NNA_ID        0x00
#define NNA_CTRL      0x04
#define NNA_STATUS    0x08
#define NNA_CMD       0x0C
#define NNA_M         0x10
#define NNA_N         0x14
#define NNA_K         0x18
#define NNA_A_ADDR    0x1C
#define NNA_B_ADDR    0x20
#define NNA_C_ADDR    0x24
#define NNA_OUT_ADDR  0x28
#define NNA_BIAS_ADDR 0x2C
#define NNA_SCALE     0x30
#define NNA_SHIFT     0x34
#define NNA_ZP        0x38
#define NNA_FLAGS     0x3C
#define NNA_DMA_SRC   0x40
#define NNA_DMA_DST   0x44
#define NNA_DMA_LEN   0x48
#define NNA_DMA_SEL   0x4C
#define NNA_CYCLES    0x50
#define NNA_RELU_ADDR 0x54
#define NNA_RELU_LEN  0x58

#define NNA_CMD_GEMM    1u
#define NNA_CMD_RELU    2u
#define NNA_CMD_REQUANT 3u
#define NNA_CMD_DMA_IN  4u
#define NNA_CMD_DMA_OUT 5u
#define NNA_CMD_CLEAR   6u

/* custom-0 encodings. GNU as .insn so no toolchain fork is required.
 * nn.wr  rd, rs1, rs2 : funct3=0  write NNA[rs2] = rs1
 * nn.rd  rd, rs1      : funct3=1  rd = NNA[rs1]
 * nn.go               : funct3=2  start
 * nn.wait rd          : funct3=3  stall until idle, rd = STATUS
 */
#define nn_wr(rs1, rs2) \
    __asm__ volatile(".insn r 0x0B, 0, 0, x0, %0, %1" :: "r"(rs1), "r"(rs2) : "memory")
#define nn_rd(rs1) ({ \
    uint32_t __rd; \
    __asm__ volatile(".insn r 0x0B, 1, 0, %0, %1, x0" : "=r"(__rd) : "r"(rs1) : "memory"); \
    __rd; })
#define nn_go() \
    __asm__ volatile(".insn r 0x0B, 2, 0, x0, x0, x0" ::: "memory")
#define nn_wait() ({ \
    uint32_t __rd; \
    __asm__ volatile(".insn r 0x0B, 3, 0, %0, x0, x0" : "=r"(__rd) :: "memory"); \
    __rd; })

/* custom-1 aliases of the same operations (second custom opcode window). */
#define nn1_wr(rs1, rs2) \
    __asm__ volatile(".insn r 0x2B, 0, 0, x0, %0, %1" :: "r"(rs1), "r"(rs2) : "memory")
#define nn1_rd(rs1) ({ \
    uint32_t __rd; \
    __asm__ volatile(".insn r 0x2B, 1, 0, %0, %1, x0" : "=r"(__rd) : "r"(rs1) : "memory"); \
    __rd; })

static inline void nna_mmio_write(uint32_t off, uint32_t val) {
    *(volatile uint32_t *)(NNA_BASE + off) = val;
}

static inline uint32_t nna_mmio_read(uint32_t off) {
    return *(volatile uint32_t *)(NNA_BASE + off);
}

void nna_write(uint32_t off, uint32_t val, int use_custom);
uint32_t nna_read(uint32_t off, int use_custom);
void nna_wait_idle(int use_custom);
void nna_gemm(const int8_t *a, const int8_t *b, int32_t *c,
              uint32_t m, uint32_t n, uint32_t k, int use_custom);
void nna_requant(const int32_t *acc, const int32_t *bias, int8_t *out,
                 uint32_t m, uint32_t n, int32_t scale, uint32_t shift,
                 int32_t zp, int relu, int use_custom);
uint32_t nna_last_cycles(int use_custom);

#endif

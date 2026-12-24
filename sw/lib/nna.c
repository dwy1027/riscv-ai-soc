#include "nna.h"

void nna_write(uint32_t off, uint32_t val, int use_custom) {
    if (use_custom) nn_wr(val, off);
    else nna_mmio_write(off, val);
}

uint32_t nna_read(uint32_t off, int use_custom) {
    if (use_custom) return nn_rd(off);
    return nna_mmio_read(off);
}

void nna_wait_idle(int use_custom) {
    if (use_custom) {
        nn_wait();
    } else {
        while (nna_mmio_read(NNA_STATUS) & 1u) {
        }
    }
}

void nna_gemm(const int8_t *a, const int8_t *b, int32_t *c,
              uint32_t m, uint32_t n, uint32_t k, int use_custom) {
    nna_write(NNA_CMD, NNA_CMD_GEMM, use_custom);
    nna_write(NNA_M, m, use_custom);
    nna_write(NNA_N, n, use_custom);
    nna_write(NNA_K, k, use_custom);
    nna_write(NNA_A_ADDR, (uint32_t)a, use_custom);
    nna_write(NNA_B_ADDR, (uint32_t)b, use_custom);
    nna_write(NNA_C_ADDR, (uint32_t)c, use_custom);
    if (use_custom) nn_go();
    else nna_write(NNA_CTRL, 1u, 0);
    nna_wait_idle(use_custom);
}

void nna_requant(const int32_t *acc, const int32_t *bias, int8_t *out,
                 uint32_t m, uint32_t n, int32_t scale, uint32_t shift,
                 int32_t zp, int relu, int use_custom) {
    nna_write(NNA_CMD, NNA_CMD_REQUANT, use_custom);
    nna_write(NNA_M, m, use_custom);
    nna_write(NNA_N, n, use_custom);
    nna_write(NNA_C_ADDR, (uint32_t)acc, use_custom);
    nna_write(NNA_BIAS_ADDR, (uint32_t)bias, use_custom);
    nna_write(NNA_OUT_ADDR, (uint32_t)out, use_custom);
    nna_write(NNA_SCALE, (uint32_t)scale, use_custom);
    nna_write(NNA_SHIFT, shift, use_custom);
    nna_write(NNA_ZP, (uint32_t)zp, use_custom);
    nna_write(NNA_FLAGS, relu ? 1u : 0u, use_custom);
    if (use_custom) nn_go();
    else nna_write(NNA_CTRL, 1u, 0);
    nna_wait_idle(use_custom);
}

uint32_t nna_last_cycles(int use_custom) {
    return nna_read(NNA_CYCLES, use_custom);
}

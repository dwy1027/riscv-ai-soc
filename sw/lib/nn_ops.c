#include "nn_ops.h"

void gemm_i8_sw(const int8_t *a, const int8_t *b, int32_t *c,
                int m, int n, int k) {
    for (int i = 0; i < m; i++) {
        for (int j = 0; j < n; j++) {
            int32_t acc = 0;
            for (int kk = 0; kk < k; kk++) {
                acc += (int32_t)a[i * k + kk] * (int32_t)b[kk * n + j];
            }
            c[i * n + j] = acc;
        }
    }
}

void requant_i8_sw(const int32_t *acc, const int32_t *bias, int8_t *out,
                   int count, int n, int32_t scale, int shift, int zp, int relu) {
    for (int i = 0; i < count; i++) {
        int32_t v = acc[i] + (bias ? bias[i % n] : 0);
        int64_t prod = (int64_t)v * (int64_t)scale;
        if (shift) {
            int32_t rnd = 1 << (shift - 1);
            v = (int32_t)((prod + rnd) >> shift);
        } else {
            v = (int32_t)prod;
        }
        v += zp;
        if (v > 127) v = 127;
        if (v < -128) v = -128;
        if (relu && v < zp) v = zp;
        out[i] = (int8_t)v;
    }
}

int argmax_i8(const int8_t *x, int n) {
    int best = 0;
    for (int i = 1; i < n; i++) {
        if (x[i] > x[best]) best = i;
    }
    return best;
}

uint32_t rdcycle(void) {
    uint32_t c;
    __asm__ volatile("csrr %0, cycle" : "=r"(c));
    return c;
}

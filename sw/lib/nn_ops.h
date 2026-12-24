#ifndef NN_OPS_H
#define NN_OPS_H

#include <stdint.h>

void gemm_i8_sw(const int8_t *a, const int8_t *b, int32_t *c,
                int m, int n, int k);
void requant_i8_sw(const int32_t *acc, const int32_t *bias, int8_t *out,
                   int count, int n, int32_t scale, int shift, int zp, int relu);
int argmax_i8(const int8_t *x, int n);
uint32_t rdcycle(void);

#endif

#include <stdint.h>
#include "uart.h"
#include "nna.h"
#include "nn_ops.h"

static int8_t A[4 * 8];
static int8_t B[8 * 4];
static int32_t C_hw[4 * 4];
static int32_t C_sw[4 * 4];

int main(void) {
    for (int i = 0; i < 32; i++) A[i] = (int8_t)(i - 16);
    for (int i = 0; i < 32; i++) B[i] = (int8_t)(3 * i - 20);

    uint32_t id = nna_mmio_read(NNA_ID);
    if (id != 0x4E4E4131u) {
        printf("bad nna id %x\n", id);
        return 1;
    }

    gemm_i8_sw(A, B, C_sw, 4, 4, 8);
    nna_gemm(A, B, C_hw, 4, 4, 8, 0);
    for (int i = 0; i < 16; i++) {
        if (C_hw[i] != C_sw[i]) {
            printf("mmio gemm mismatch i=%d hw=%d sw=%d\n", i, C_hw[i], C_sw[i]);
            return 2;
        }
    }

    nna_gemm(A, B, C_hw, 4, 4, 8, 1);
    for (int i = 0; i < 16; i++) {
        if (C_hw[i] != C_sw[i]) {
            printf("custom gemm mismatch i=%d hw=%d sw=%d\n", i, C_hw[i], C_sw[i]);
            return 3;
        }
    }

    int8_t out_hw[16];
    int8_t out_sw[16];
    int32_t bias[4] = {10, -10, 20, -20};
    nna_requant(C_hw, bias, out_hw, 4, 4, 3, 4, 0, 1, 1);
    requant_i8_sw(C_sw, bias, out_sw, 16, 4, 3, 4, 0, 1);
    for (int i = 0; i < 16; i++) {
        if (out_hw[i] != out_sw[i]) {
            printf("requant mismatch i=%d hw=%d sw=%d\n", i, out_hw[i], out_sw[i]);
            return 4;
        }
    }

    printf("nna smoke passed cycles=%u\n", nna_last_cycles(1));
    return 0;
}

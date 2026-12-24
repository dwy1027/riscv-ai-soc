#include <stdint.h>
#include "uart.h"
#include "nna.h"
#include "nn_ops.h"
#include "mnist_model.h"
#include "mnist_rtl_images.h"

#ifndef USE_NNA
#define USE_NNA 1
#endif
#ifndef USE_CUSTOM
#define USE_CUSTOM 1
#endif

static int8_t hidden[MNIST_H];
static int32_t acc1[MNIST_H];
static int32_t acc2[MNIST_OUT];
static int8_t logits[MNIST_OUT];

static int infer_one(const int8_t *img) {
#if USE_NNA
    nna_gemm(img, mnist_w1, acc1, 1, MNIST_H, MNIST_IN, USE_CUSTOM);
    nna_requant(acc1, mnist_b1, hidden, 1, MNIST_H, MNIST_SCALE1, MNIST_SHIFT1,
                MNIST_ZP, 1, USE_CUSTOM);
    nna_gemm(hidden, mnist_w2, acc2, 1, MNIST_OUT, MNIST_H, USE_CUSTOM);
    nna_requant(acc2, mnist_b2, logits, 1, MNIST_OUT, MNIST_SCALE2, MNIST_SHIFT2,
                MNIST_ZP, 0, USE_CUSTOM);
#else
    gemm_i8_sw(img, mnist_w1, acc1, 1, MNIST_H, MNIST_IN);
    requant_i8_sw(acc1, mnist_b1, hidden, MNIST_H, MNIST_H, MNIST_SCALE1, MNIST_SHIFT1,
                  MNIST_ZP, 1);
    gemm_i8_sw(hidden, mnist_w2, acc2, 1, MNIST_OUT, MNIST_H);
    requant_i8_sw(acc2, mnist_b2, logits, MNIST_OUT, MNIST_OUT, MNIST_SCALE2, MNIST_SHIFT2,
                  MNIST_ZP, 0);
#endif
    return argmax_i8(logits, MNIST_OUT);
}

int main(void) {
    int correct = 0;
    uint32_t c0 = rdcycle();
    for (int i = 0; i < MNIST_RTL_COUNT; i++) {
        const int8_t *img = &mnist_rtl_images[i * MNIST_IN];
        int pred = infer_one(img);
        if (pred == (int)mnist_rtl_labels[i]) correct++;
        printf("img %d pred %d label %d\n", i, pred, (int)mnist_rtl_labels[i]);
    }
    uint32_t c1 = rdcycle();
    printf("mode %s correct %d/%d cycles %u\n",
#if USE_NNA
           "nna",
#else
           "sw",
#endif
           correct, MNIST_RTL_COUNT, (unsigned)(c1 - c0));
    // Completion is success; label accuracy is reported separately because a
    // quantized model is not required to classify every sample correctly.
    return 0;
}

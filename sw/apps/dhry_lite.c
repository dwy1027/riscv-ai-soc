/* Small Dhrystone-style integer kernel used only for cycle/CPI measurement. */
#include <stdint.h>
#include "uart.h"
#include "nn_ops.h"

static int kernel(int n) {
    int a = 1, b = 2, c = 3, d = 4;
    for (int i = 0; i < n; i++) {
        a = a + b;
        b = b ^ c;
        c = c + d;
        d = d ^ a;
        a = a * 3;
        b = b + (c >> 1);
        if (a > 100000) a -= 100000;
    }
    return a + b + c + d;
}

int main(void) {
    const int n = 2000;
    uint32_t c0 = rdcycle();
    int r = kernel(n);
    uint32_t c1 = rdcycle();
    printf("dhry_lite n=%d result=%d cycles=%u\n", n, r, (unsigned)(c1 - c0));
    return (r != 0) ? 0 : 1;
}

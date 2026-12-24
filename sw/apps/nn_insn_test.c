#include <stdint.h>
#include "uart.h"
#include "nna.h"

int main(void) {
    uint32_t id_mmio = nna_mmio_read(NNA_ID);
    uint32_t id_c0 = nn_rd(NNA_ID);
    uint32_t id_c1 = nn1_rd(NNA_ID);
    printf("id mmio=%x c0=%x c1=%x\n", id_mmio, id_c0, id_c1);

    nn_wr(0x55aa55aau, NNA_M);
    uint32_t m = nn_rd(NNA_M);
    printf("m=%x\n", m);
    if (id_c0 != id_mmio || id_c1 != id_mmio || m != 0x55aa55aau) return 1;
    return 0;
}

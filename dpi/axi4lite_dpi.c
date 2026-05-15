// DPI-C golden model for axi4lite_slave
// Maintains a shadow register bank; called from UVM TB for reference checking.
#include "svdpi.h"
#include <stdint.h>
#include <stdio.h>

static uint32_t shadow[4] = {0, 0, 0xDEADBEEFu, 0xFFFFFFFFu};

void dpi_reg_reset(void) {
    shadow[0] = 0;
    shadow[1] = 0;
    shadow[2] = 0xDEADBEEFu;
    shadow[3] = 0xFFFFFFFFu;
}

// Update shadow on a write. reg_idx = addr[3:2], strb is byte-enable mask.
void dpi_reg_write(unsigned int reg_idx, unsigned int data, unsigned int strb) {
    uint32_t mask = 0;
    int i;
    for (i = 0; i < 4; i++)
        if (strb & (1u << i)) mask |= (0xFFu << (i * 8));
    switch (reg_idx & 3u) {
        case 0: shadow[0] = (shadow[0] & ~mask) | (data & mask); break;
        case 1: shadow[1] = (shadow[1] & ~mask) | (data & mask); break;
        case 2: break;                                       /* RO */
        case 3: shadow[3] &= ~(data & mask);                /* W1C */
    }
}

// Return expected read data and advance shadow state (clear-on-read for reg3).
unsigned int dpi_reg_read(unsigned int reg_idx) {
    uint32_t val;
    switch (reg_idx & 3u) {
        case 0:  val = shadow[0]; break;
        case 1:  val = shadow[1]; break;
        case 2:  val = shadow[2]; break;
        case 3:  val = shadow[3]; shadow[3] = 0; break;  /* RC */
        default: val = 0;
    }
    return (unsigned int)val;
}

// Non-destructive peek (does NOT apply clear-on-read).
unsigned int dpi_reg_peek(unsigned int reg_idx) {
    return (reg_idx < 4) ? (unsigned int)shadow[reg_idx & 3u] : 0u;
}

// Returns 1 if actual matches expected (applying clear-on-read), 0 on mismatch.
int dpi_check_read(unsigned int reg_idx, unsigned int actual) {
    unsigned int expected = dpi_reg_read(reg_idx);
    if (expected != actual) {
        printf("[DPI] MISMATCH reg[%u] expected=0x%08X actual=0x%08X\n",
               reg_idx, expected, actual);
        return 0;
    }
    return 1;
}

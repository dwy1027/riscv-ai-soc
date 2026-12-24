#include <stdint.h>
#include <stdarg.h>

#define UART_TX     (*(volatile uint32_t *)0x10000000u)
#define UART_STATUS (*(volatile uint32_t *)0x10000004u)

void uart_putc(char c) {
    while ((UART_STATUS & 1u) == 0u) {
    }
    UART_TX = (uint32_t)(uint8_t)c;
}

void uart_puts(const char *s) {
    while (*s) {
        if (*s == '\n') uart_putc('\r');
        uart_putc(*s++);
    }
}

static void print_uint(unsigned v, unsigned base) {
    char buf[16];
    int n = 0;
    if (v == 0) {
        uart_putc('0');
        return;
    }
    while (v) {
        unsigned d = v % base;
        buf[n++] = (char)(d < 10 ? '0' + d : 'a' + (d - 10));
        v /= base;
    }
    while (n--) uart_putc(buf[n]);
}

static void print_int(int v) {
    if (v < 0) {
        uart_putc('-');
        print_uint((unsigned)(-v), 10);
    } else {
        print_uint((unsigned)v, 10);
    }
}

int printf(const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    for (; *fmt; fmt++) {
        if (*fmt != '%') {
            if (*fmt == '\n') uart_putc('\r');
            uart_putc(*fmt);
            continue;
        }
        fmt++;
        switch (*fmt) {
        case 's': uart_puts(va_arg(ap, const char *)); break;
        case 'c': uart_putc((char)va_arg(ap, int)); break;
        case 'd': print_int(va_arg(ap, int)); break;
        case 'u': print_uint(va_arg(ap, unsigned), 10); break;
        case 'x': print_uint(va_arg(ap, unsigned), 16); break;
        case '%': uart_putc('%'); break;
        default: uart_putc('%'); uart_putc(*fmt); break;
        }
    }
    va_end(ap);
    return 0;
}

void tohost_exit(int code) {
    volatile uint32_t *tohost = (volatile uint32_t *)0x10002000u;
    *tohost = (code == 0) ? 1u : (((uint32_t)code << 1) | 1u);
    for (;;) {
    }
}

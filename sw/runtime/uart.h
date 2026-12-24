#ifndef UART_H
#define UART_H

void uart_putc(char c);
void uart_puts(const char *s);
int printf(const char *fmt, ...);
void tohost_exit(int code);

#endif

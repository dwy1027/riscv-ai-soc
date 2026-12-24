// Verilator testbench for soc_top.
#include "Vsoc_top.h"
#include "verilated.h"

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <string>

static vluint64_t main_time = 0;
double sc_time_stamp() { return main_time; }

static void tick(Vsoc_top* top) {
  top->clk = 0;
  top->eval();
  top->clk = 1;
  top->eval();
  main_time++;
}

int main(int argc, char** argv) {
  Verilated::commandArgs(argc, argv);
  uint64_t max_cycles = 20000000ULL;
  for (int i = 1; i < argc; i++) {
    std::string a = argv[i];
    if (a.rfind("+MAX_CYCLES=", 0) == 0) {
      max_cycles = std::strtoull(a.c_str() + 12, nullptr, 0);
    }
  }

  Vsoc_top* top = new Vsoc_top;
  top->clk = 0;
  top->rst_n = 0;
  top->eval();
  for (int i = 0; i < 8; i++) tick(top);
  top->rst_n = 1;

  uint64_t cycles = 0;
  size_t uart_len = 0;
  bool finished = false;
  uint32_t tohost = 0;

  while (cycles < max_cycles && !Verilated::gotFinish()) {
    tick(top);
    cycles++;
    if (top->uart_tx_valid) {
      char c = static_cast<char>(top->uart_tx_data);
      uart_len++;
      std::fputc(c, stdout);
      std::fflush(stdout);
    }
    if (top->tohost_done) {
      finished = true;
      tohost = top->tohost_val;
      break;
    }
  }

  std::printf("\nCYCLES %llu TOHOST 0x%08x PC 0x%08x UART_LEN %zu\n",
              (unsigned long long)cycles, tohost, top->dbg_pc, uart_len);

  top->final();
  delete top;
  if (!finished) {
    std::printf("TIMEOUT\n");
    return 1;
  }
  return (tohost == 1) ? 0 : 1;
}

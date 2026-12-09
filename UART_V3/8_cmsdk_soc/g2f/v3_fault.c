/* G2F : Cortex-M0 bus-error path for UART V3 (STRICT_APB_ERR = 1)
 *   V3 PSLVERR -> CMSDK AHB-to-APB bridge HRESP ERROR -> Cortex-M0 HardFault
 *   The HardFault handler records the stacked PC, checks it is the exact
 *   faulting load / store, steps over it (16-bit Thumb LDR/STR) and returns,
 *   so several error cases run in one program and normal traffic is checked
 *   after them.
 * console : CMSDK UART2 (0x4000_6000) -> P1[5] -> tb uart capture
 * DUT     : UART V3 (0x4000_C000) on APB expansion port 12
 */
#include <stdint.h>

#define REG(a)          (*(volatile uint32_t *)(a))

/* CMSDK UART2 (console) */
#define U2_BASE         0x40006000u
#define U2_DATA         REG(U2_BASE + 0x00)
#define U2_STATE        REG(U2_BASE + 0x04)
#define U2_CTRL         REG(U2_BASE + 0x08)
#define U2_BAUDDIV      REG(U2_BASE + 0x10)
#define GPIO1_ALTSET    REG(0x40011018u)

/* UART V3 */
#define V3_BASE         0x4000C000u
#define V3_TXDATA       REG(V3_BASE + 0x00)
#define V3_RXDATA_A     (V3_BASE + 0x04)
#define V3_RXDATA       REG(V3_RXDATA_A)
#define V3_STATUS       REG(V3_BASE + 0x08)
#define V3_CTRL         REG(V3_BASE + 0x0C)
#define V3_BAUDDIV      REG(V3_BASE + 0x10)
#define V3_FIFO_LEVEL   REG(V3_BASE + 0x1C)
#define V3_UNMAPPED_A   (V3_BASE + 0x20)            /* inside slot, no register */

#define CTRL_EN         (1u << 0)
#define CTRL_TXEN       (1u << 1)
#define CTRL_RXEN       (1u << 2)
#define CTRL_LOOP       (1u << 7)
#define ST_RXEMPTY      (1u << 2)

volatile uint32_t g_hf_cnt;                         /* HardFault entries */
volatile uint32_t g_hf_pc;                          /* stacked PC of the last one */
static uint32_t   g_fail;

/* exact faulting instructions : low registers -> 16-bit LDR / STR encodings */
extern char fault_ld[], fault_st[];
__attribute__((noinline)) uint32_t bus_read(uint32_t a)
{
    uint32_t v = 0xDEADBEEFu;
    __asm volatile (".global fault_ld\nfault_ld:\n\tldr %0, [%1]" : "+l"(v) : "l"(a) : "memory");
    return v;
}
__attribute__((noinline)) void bus_write(uint32_t a, uint32_t d)
{
    __asm volatile (".global fault_st\nfault_st:\n\tstr %1, [%0]" : : "l"(a), "l"(d) : "memory");
}

/* ---------------- console ---------------- */
static void con_init(void)
{
    U2_BAUDDIV   = 16;
    U2_CTRL      = 0x41;
    GPIO1_ALTSET = 0x20;
}
static void con_putc(char c)
{
    while (U2_STATE & 1u) ;
    U2_DATA = (uint32_t)c;
}
static void con_puts(const char *s) { while (*s) con_putc(*s++); }
static void con_hex(uint32_t v, int n)
{
    static const char h[] = "0123456789ABCDEF";
    for (int i = (n - 1) * 4; i >= 0; i -= 4) con_putc(h[(v >> i) & 0xF]);
}
static void check(const char *name, uint32_t got, uint32_t exp)
{
    con_puts(got == exp ? "PASS: " : "FAIL: ");
    con_puts(name);
    con_puts(" = 0x"); con_hex(got, 8);
    if (got != exp) { con_puts(" exp 0x"); con_hex(exp, 8); g_fail++; }
    con_putc('\n');
}

/* one error case : run it, then expect exactly one more HardFault at 'pc' */
static void expect_fault(const char *name, uint32_t before, uint32_t pc)
{
    con_puts("CASE: "); con_puts(name); con_putc('\n');
    check("  HardFault count +1", g_hf_cnt - before, 1);
    check("  stacked PC = faulting instr", g_hf_pc, pc);
}

int main(void)
{
    uint32_t n, v;

    con_init();
    con_puts("G2F: Cortex-M0 + UART V3 bus error -> HardFault\n");

    /* 0. legal accesses : no fault */
    V3_BAUDDIV = 1;
    V3_CTRL    = CTRL_EN | CTRL_TXEN | CTRL_RXEN | CTRL_LOOP;
    check("BAUDDIV", bus_read(V3_BASE + 0x10) & 0xFFFF, 1);
    check("CTRL", V3_CTRL & 0xFF, 0x87);
    check("HardFault count (legal only)", g_hf_cnt, 0);

    /* 1. read of an unmapped offset inside the slot */
    n = g_hf_cnt;
    bus_read(V3_UNMAPPED_A);
    expect_fault("read  0x4000C020 (unmapped)", n, (uint32_t)fault_ld);

    /* 2. write to a read-only register */
    n = g_hf_cnt;
    bus_write(V3_RXDATA_A, 0x55);
    expect_fault("write RXDATA (read-only)", n, (uint32_t)fault_st);

    /* 3. read RXDATA while the RX FIFO is empty */
    check("STATUS rxEmpty before", V3_STATUS & ST_RXEMPTY, ST_RXEMPTY);
    n = g_hf_cnt;
    bus_read(V3_RXDATA_A);
    expect_fault("read  RXDATA while empty", n, (uint32_t)fault_ld);

    /* 4. refused accesses changed nothing, the bus still works */
    check("BAUDDIV after faults", V3_BAUDDIV & 0xFFFF, 1);
    check("CTRL after faults", V3_CTRL & 0xFF, 0x87);
    check("FIFO_LEVEL after faults", V3_FIFO_LEVEL & 0x1F1F, 0);
    V3_TXDATA = 0xC3;                                   /* internal loopback */
    for (n = 0; n < 20000 && (V3_STATUS & ST_RXEMPTY); n++) ;
    v = V3_RXDATA;
    check("loopback byte after faults", v & 0xFF, 0xC3);
    check("HardFault count total", g_hf_cnt, 3);

    con_puts(g_fail ? "** V3 UART G2F FAIL **\n" : "** V3 UART G2F ALL PASS **\n");
    con_putc(0x04);
    for (;;) ;
}

/* ---------------- HardFault : record and step over ----------------
 * Cortex-M0 has no BusFault : an AHB ERROR on a data access escalates to
 * HardFault. Frame on MSP (no PSP use) : r0 r1 r2 r3 r12 lr pc xpsr.
 * hf_c is reached with a tail branch, so LR still holds EXC_RETURN and its
 * normal return performs the exception return. */
void hf_c(uint32_t *sf)
{
    g_hf_cnt++;
    g_hf_pc = sf[6];
    if (g_hf_cnt > 8) { con_puts("FAIL: HardFault loop\n"); con_putc(0x04); for (;;) ; }
    sf[6] += 2;                                         /* 16-bit LDR / STR */
}
__attribute__((naked)) void HardFault_Handler(void)
{
    __asm volatile (
        "movs r0, #4      \n"
        "mov  r1, lr      \n"
        "tst  r0, r1      \n"
        "beq  1f          \n"
        "mrs  r0, psp     \n"
        "b    hf_c        \n"
        "1:               \n"
        "mrs  r0, msp     \n"
        "b    hf_c        \n");
}

/* ---------------- startup ---------------- */
extern uint32_t _sidata, _sdata, _edata, _sbss, _ebss, _estack;
void Reset_Handler(void)
{
    uint32_t *s = &_sidata, *d = &_sdata;
    while (d < &_edata) *d++ = *s++;
    for (d = &_sbss; d < &_ebss; ) *d++ = 0;
    main();
    for (;;) ;
}
void Default_Handler(void) { con_puts("FAIL: unexpected exception\n"); con_putc(0x04); for (;;) ; }

__attribute__((section(".vectors"), used))
void (* const vectors[16 + 32])(void) = {
    (void (*)(void))&_estack,
    Reset_Handler, Default_Handler, HardFault_Handler,
    0, 0, 0, 0, 0, 0, 0, Default_Handler, 0, 0, Default_Handler, Default_Handler,
    [16 + 0 ... 16 + 31] = Default_Handler,
};

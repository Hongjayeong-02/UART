/* G2 : Cortex-M0 (CMSDK) firmware test for UART V3 on APB expansion port 12
 * console : CMSDK UART2 (0x4000_6000) -> P1[5] -> tb uart capture
 * DUT     : UART V3 (0x4000_C000), IRQ line 16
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
#define V3_RXDATA       REG(V3_BASE + 0x04)
#define V3_STATUS       REG(V3_BASE + 0x08)
#define V3_CTRL         REG(V3_BASE + 0x0C)
#define V3_BAUDDIV      REG(V3_BASE + 0x10)
#define V3_IRQ_EN       REG(V3_BASE + 0x14)
#define V3_IRQ_STATUS   REG(V3_BASE + 0x18)
#define V3_FIFO_LEVEL   REG(V3_BASE + 0x1C)

#define CTRL_EN         (1u << 0)
#define CTRL_TXEN       (1u << 1)
#define CTRL_RXEN       (1u << 2)
#define CTRL_LOOP       (1u << 7)
#define ST_TXEMPTY      (1u << 0)
#define ST_RXEMPTY      (1u << 2)
#define IRQ_RXNE        (1u << 0)

#define NVIC_ISER       REG(0xE000E100u)
#define NVIC_ICPR       REG(0xE000E280u)
#define V3_IRQn         16

static volatile uint32_t g_isr_cnt;
static volatile uint32_t g_rx_cnt;
static volatile uint32_t g_rx_buf[8];   /* word buffer: see SRAM byte-write check */
static volatile uint8_t  g_bytes[4];
static uint32_t          g_fail;

/* ---------------- console ---------------- */
static void con_init(void)
{
    U2_BAUDDIV   = 16;
    U2_CTRL      = 0x41;           /* TX enable + high-speed test mode (as hello.hex) */
    GPIO1_ALTSET = 0x20;           /* P1[5] = UART2 TXD */
}
static void con_putc(char c)
{
    while (U2_STATE & 1u) ;        /* TX buffer full */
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

/* ---------------- V3 RX interrupt ---------------- */
void V3_IRQHandler(void)
{
    g_isr_cnt++;
    while (!(V3_STATUS & ST_RXEMPTY)) {          /* drain RX FIFO -> level IRQ drops */
        uint32_t d = V3_RXDATA;
        if (g_rx_cnt < 8) g_rx_buf[g_rx_cnt] = d & 0xFF;
        g_rx_cnt++;
    }
}

int main(void)
{
    static const uint8_t tx[3] = {0xA5, 0x5A, 0x3C};

    con_init();
    con_puts("G2: Cortex-M0 + UART V3 (APB slot 12)\n");

    /* 0. tb SRAM model byte-write check (STRB to SRAM) */
    g_bytes[0] = 0x11; g_bytes[1] = 0x22; g_bytes[2] = 0x33; g_bytes[3] = 0x44;
    con_puts("INFO: SRAM byte write -> word = 0x");
    con_hex(*(volatile uint32_t *)g_bytes, 8);
    con_puts(*(volatile uint32_t *)g_bytes == 0x44332211u ? " (byte lanes OK)\n" : " (byte lanes NOT kept)\n");

    /* 1. register access over AHB-APB bridge (V3 reads have 1 wait state) */
    V3_BAUDDIV = 1;                               /* bit = 16*(1+1) = 32 PCLK */
    check("BAUDDIV", V3_BAUDDIV & 0xFFFF, 1);
    V3_CTRL = CTRL_EN | CTRL_TXEN | CTRL_RXEN | CTRL_LOOP;
    check("CTRL", V3_CTRL & 0xFF, 0x87);
    check("STATUS idle (txE,rxE)", V3_STATUS & 0x5, 0x5);

    /* 2. interrupt-driven loopback */
    V3_IRQ_EN = IRQ_RXNE;
    NVIC_ICPR = 1u << V3_IRQn;
    NVIC_ISER = 1u << V3_IRQn;
    __asm volatile ("cpsie i");

    for (int i = 0; i < 3; i++) V3_TXDATA = tx[i];

    for (volatile uint32_t t = 0; t < 20000 && g_rx_cnt < 3; t++) ;

    check("RX count", g_rx_cnt, 3);
    check("RX[0]", g_rx_buf[0], tx[0]);
    check("RX[1]", g_rx_buf[1], tx[1]);
    check("RX[2]", g_rx_buf[2], tx[2]);
    check("ISR entered (>0)", g_isr_cnt > 0, 1);
    check("FIFO_LEVEL after", V3_FIFO_LEVEL & 0x1F1F, 0);
    check("STATUS txE,rxE", V3_STATUS & 0x5, 0x5);

    /* 3. bus error path: unmapped offset inside slot -> PSLVERR (STRICT)
          CMSDK bridge forwards PSLVERR as AHB ERROR -> HardFault, so only
          the non-error side is checked here; see G1 for PSLVERR detail. */

    con_puts(g_fail ? "** V3 UART G2 FAIL **\n" : "** V3 UART G2 ALL PASS **\n");
    con_putc(0x04);                               /* tb uart capture: end sim */
    for (;;) ;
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
void HardFault_Handler(void) { con_puts("FAIL: HardFault\n"); con_putc(0x04); for (;;) ; }

__attribute__((section(".vectors"), used))
void (* const vectors[16 + 32])(void) = {
    (void (*)(void))&_estack,
    Reset_Handler, Default_Handler, HardFault_Handler,
    0, 0, 0, 0, 0, 0, 0, Default_Handler, 0, 0, Default_Handler, Default_Handler,
    [16 + 0 ... 16 + 31] = Default_Handler,
    [16 + V3_IRQn] = V3_IRQHandler,
};

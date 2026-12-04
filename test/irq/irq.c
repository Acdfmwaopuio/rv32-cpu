/* irq.c — rv32-cpu C 版中断测试（freestanding，无 libc、无启动代码；asm 版见 irq.S）
 *
 * 流程：_start 设 sp、手动清 .bss → mtvec←handler(0x100) → 开 mie.MEIE、
 *       mstatus.MIE → 单条自旋等 tb 打 irq；handler 把 mstatus/mepc/mcause
 *       快照到全局镜像、g_entries+1、mret 返回。tb 打两次中断，断言两层：
 *       硬件 CSR 行为（压栈 0x8→0x80、弹栈→0x88、mtvec 跳转）+
 *       C 镜像经 SRAM 回读（g_mepc 必须等于硬件 mepc，两条独立路径互证）。
 *
 * 无启动代码逼出来的四个手法：
 *  - CSR 访问：GCC 没有能承载 CSR 号的 "i" 约束，用字符串化把 gas 的 ABI 名
 *    （mstatus=0x300, mie=0x304, mtvec=0x305, mepc=0x341, mcause=0x342）
 *    拼进 asm 模板；
 *  - 编译加 -msmall-data-limit=0：gp（x3）无人初始化，禁掉小数据 gp 相对寻址，
 *    否则全局变量访问全打到 0 地址附近；
 *  - sp 在 _start 显式设置；.bss（g_*，默认脚本排在 0x1200，超出 1KB hex 覆盖）
 *    由 _start 在开中断前手动清零（微 crt0），否则 g_entries 从 nop 填充值
 *    0x13 起步；
 *  - handler 用 section(".trap")+aligned(0x100) 让链接器放到 0x100
 *    （mtvec 低 2 位被硬件清零，须 4 字节对齐）；以内联 mret 收尾、不走
 *    函数尾——主循环只自旋，caller-saved 寄存器被 clobber 无所谓；
 *    镜像变量必须 volatile，保证存储先于 mret 落地。
 *
 * 约定（tb 断言用）：trap#1 压栈后 mstatus=0x80、mret 后=0x88；
 * mcause=0x8000000B；g_entries 期望 2；g_mepc 与硬件 mepc 一致（spin_loop）。
 */
#include <stdint.h>   /* freestanding 头：仅类型定义，-nostdlib 下可用 */

/* CSR 访问：地址必须进汇编字符串，GCC 没有通用 "i" 约束可承载 CSR 号，
 * 故用字符串化 + gas 的 ABI 名 */
#define csr_read(csr) \
    ({ uint32_t v__; asm volatile("csrr %0, " #csr : "=r"(v__)); v__; })
#define csr_write(csr, val) \
    asm volatile("csrw " #csr ", %0" :: "r"(val))
#define csr_set(csr, mask) \
    asm volatile("csrs " #csr ", %0" :: "r"(mask))

/* C 侧镜像：handler 把硬件现场抄到这里，tb 经 SRAM 回读核对。
 * 零初始化变量会落在 .bss（默认脚本排在 0x1200，超出 1KB hex 覆盖），
 * 本环境没有 crt0 清 .bss——由 _start 在开中断前手动清零（微 crt0）。 */
volatile uint32_t g_mstatus = 0;
volatile uint32_t g_mepc    = 0;
volatile uint32_t g_mcause  = 0;
volatile uint32_t g_entries = 0;

__attribute__((section(".trap"), aligned(0x100), noinline))
void trap_handler(void)
{
    g_mstatus = csr_read(mstatus);   /* 期望 0x80: MPIE=1, MIE=0 */
    g_mepc    = csr_read(mepc);      /* 期望 = spin_loop 地址    */
    g_mcause  = csr_read(mcause);    /* 期望 0x8000000B          */
    g_entries = g_entries + 1;
    asm volatile("mret");            /* 弹栈: MIE<-MPIE, MPIE<-1 */
}

void _start(void)
{
    asm volatile("li sp, 0x1000");   /* 栈顶：程序+数据之上，SRAM 空地 */

    /* 微 crt0：手动清 .bss（本测试仅此 16 字节），必须在开中断前完成 */
    g_mstatus = 0; g_mepc = 0; g_mcause = 0; g_entries = 0;

    csr_write(mtvec, (uint32_t)trap_handler);
    csr_set(mie, 1u << 3);           /* mie.MEIE(bit3) <- 1 */
    csr_set(mstatus, 1u << 3);       /* mstatus.MIE(bit3) <- 1 */

    asm volatile(".global spin_loop\n"
                 "spin_loop: j spin_loop"); /* 单条自旋：mepc 可精确断言 */
    for (;;) ;                           /* 不会到达（mret 直接回自旋） */
}

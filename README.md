# ipirq

OpenXiRang `L4` 平台象限中断控制器域工作区，收敛 7 个独立可寻址逻辑包：

- `aclint`：RISC-V ACLINT / CLINT 核间软件与计时器中断控制器
- `aplic`：RISC-V AIA 高级平台级中断控制器（兼容 PLIC）
- `imsic`：RISC-V AIA 来信中断文件控制器
- `gic`：ARM GIC 通用中断控制器
- `apic`：x86 APIC / IOAPIC 中断控制器
- `lpic`：龙芯架构中断控制器
- `evunit`：事件单元与中断唤醒控制器

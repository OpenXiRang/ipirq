# lpic

LoongArch PCH-PIC / EIOINTC interrupt controller + optional MailSend IPI IP (`RegIf` APB4 slave).

## Features

- Standard LoongArch LS7A PCH-PIC registers (`INT_ID`, `INT_MASK`, `HTMSI_EN`, `INT_EDGE`, `INT_CLR`, `INT_POL`, `INT_ISR`, `IRQ_INJ`).
- Optional multi-hart MailSend IPI + 2x32-bit mailbox (`ipi` feature).

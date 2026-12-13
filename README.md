<div align="center">

<h1>ipirq</h1>

<a href="https://github.com/OpenXiRang/xrspec"><img alt="spec" src="https://img.shields.io/badge/spec-v2.0.0-4C6A92?style=flat-square"></a>
<img alt="layer" src="https://img.shields.io/badge/layer-L4-2E3440?style=flat-square">
<a href="LICENSE-MIT"><img alt="MIT" src="https://img.shields.io/badge/MIT-5E81AC?style=flat-square"></a>
<a href="LICENSE-APACHE"><img alt="Apache-2.0" src="https://img.shields.io/badge/Apache--2.0-6D8CB5?style=flat-square"></a>
<a href="LICENSE-MULAN"><img alt="MulanPSL-2.0" src="https://img.shields.io/badge/MulanPSL--2.0-8FC6D6?style=flat-square"></a>

<sub>Pend · Route · Claim — Interrupt controllers across RV, ARM, x86, LA, and PULP. (7 packages).</sub>

</div>

<hr>

<h3>Packages</h3>

<div align="center">
<table>
<tr><th align="center" valign="middle"><small><small>Package</small></small></th><th align="center" valign="middle"><small><small>Maturity</small></small></th><th align="center" valign="middle"><small><small>Summary</small></small></th></tr>
<tr><td align="center" valign="middle"><small><small><code>aclint</code></small></small></td><td align="center" valign="middle"><small><small><code>formal</code></small></small></td><td align="center" valign="middle"><small><small>CLINT and ACLINT from one module, with optional mtime pause control and self-discovery IDs.</small></small></td></tr>
<tr><td align="center" valign="middle"><small><small><code>apic</code></small></small></td><td align="center" valign="middle"><small><small><code>simulated</code></small></small></td><td align="center" valign="middle"><small><small>Multi-mode x86 interrupt controller supporting IOAPIC, dual-phase 8259A PIC, and Local APIC with LVT timer.</small></small></td></tr>
<tr><td align="center" valign="middle"><small><small><code>aplic</code></small></small></td><td align="center" valign="middle"><small><small><code>formal</code></small></small></td><td align="center" valign="middle"><small><small>AIA APLIC (Direct and MSI delivery) with one-click fallback to legacy PLIC.</small></small></td></tr>
<tr><td align="center" valign="middle"><small><small><code>evunit</code></small></small></td><td align="center" valign="middle"><small><small><code>simulated</code></small></small></td><td align="center" valign="middle"><small><small>Multi-core masked event dispatcher and hardware synchronization barrier in BSV and BH.</small></small></td></tr>
<tr><td align="center" valign="middle"><small><small><code>gic</code></small></small></td><td align="center" valign="middle"><small><small><code>simulated</code></small></small></td><td align="center" valign="middle"><small><small>ARM GICv2/v3 interrupt controller with distributor enable/pending/active/priority arbitration, atomic IAR/EOIR, and optional ITS MSI.</small></small></td></tr>
<tr><td align="center" valign="middle"><small><small><code>imsic</code></small></small></td><td align="center" valign="middle"><small><small><code>simulated</code></small></small></td><td align="center" valign="middle"><small><small>The machine-level interrupt file of the RISC-V Advanced Interrupt Architecture, one per hart.</small></small></td></tr>
<tr><td align="center" valign="middle"><small><small><code>lpic</code></small></small></td><td align="center" valign="middle"><small><small><code>simulated</code></small></small></td><td align="center" valign="middle"><small><small>LoongArch LS7A PCH-PIC and MailSend IPI interrupt controller with polarity, edge/level, and mask registers.</small></small></td></tr>
</table>
</div>

<h3>Verify</h3>

```console
$ xirang lint <package>
$ xirang test <package>
```

<hr>

<h3>License</h3>

Licensed under [MIT](LICENSE-MIT), [Apache-2.0](LICENSE-APACHE), or [MulanPSL-2.0](LICENSE-MULAN).

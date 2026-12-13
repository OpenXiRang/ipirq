<div align="center">

<h1>aplic</h1>

<a href="https://github.com/OpenXiRang/xrspec"><img alt="spec" src="https://img.shields.io/badge/spec-v0.3-2E3440?style=flat-square"></a>
<img alt="lang" src="https://img.shields.io/badge/lang-BSV+BH-4C6A92?style=flat-square">
<img alt="bus" src="https://img.shields.io/badge/bus-flat-5E81AC?style=flat-square">
<a href="LICENSE-MIT"><img alt="MIT" src="https://img.shields.io/badge/MIT-5E81AC?style=flat-square"></a>
<a href="LICENSE-APACHE"><img alt="Apache-2.0" src="https://img.shields.io/badge/Apache--2.0-6D8CB5?style=flat-square"></a>
<a href="LICENSE-MULAN"><img alt="MulanPSL-2.0" src="https://img.shields.io/badge/MulanPSL--2.0-8FC6D6?style=flat-square"></a>

<sub>AIA APLIC (Direct and MSI delivery) with one-click fallback to legacy PLIC.</sub>

</div>

<hr>

<h3>Configuration</h3>

<div align="center">
<table>
<tr><th align="center" valign="middle"><small>Knob</small></th><th align="center" valign="middle"><small>Default</small></th><th align="center" valign="middle"><small>Type / Domain</small></th><th align="center" valign="middle"><small>Description</small></th></tr>
<tr><td align="center" valign="middle"><small><code>sources</code></small></td><td align="center" valign="middle"><small><code>32</code></small></td><td align="center" valign="middle"><small><code>[1, 63]</code></small></td><td align="center" valign="middle"><small>Parameter sources</small></td></tr>
<tr><td align="center" valign="middle"><small><code>contexts</code></small></td><td align="center" valign="middle"><small><code>2</code></small></td><td align="center" valign="middle"><small><code>[1, 16]</code></small></td><td align="center" valign="middle"><small>Parameter contexts</small></td></tr>
<tr><td align="center" valign="middle"><small><code>mode</code></small></td><td align="center" valign="middle"><small><code>aplic</code></small></td><td align="center" valign="middle"><small><code>bool</code></small></td><td align="center" valign="middle"><small>Feature toggle mode</small></td></tr>
<tr><td align="center" valign="middle"><small><code>aplicMsi</code></small></td><td align="center" valign="middle"><small><code>False</code></small></td><td align="center" valign="middle"><small><code>bool</code></small></td><td align="center" valign="middle"><small>Feature toggle aplicMsi</small></td></tr>
<tr><td align="center" valign="middle"><small><code>irqSet</code></small></td><td align="center" valign="middle"><small><code>False</code></small></td><td align="center" valign="middle"><small><code>bool</code></small></td><td align="center" valign="middle"><small>Feature toggle irqSet</small></td></tr>
<tr><td align="center" valign="middle"><small><code>edgeTrig</code></small></td><td align="center" valign="middle"><small><code>False</code></small></td><td align="center" valign="middle"><small><code>bool</code></small></td><td align="center" valign="middle"><small>Feature toggle edgeTrig</small></td></tr>
</table>
</div>

<details>
<summary><sub>Register Map</sub></summary>

<br />

<div align="center">
<table>
<tr><th align="center" valign="middle"><small>Offset</small></th><th align="center" valign="middle"><small>Register</small></th><th align="center" valign="middle"><small>Description</small></th></tr>
<tr><td align="center" valign="middle"><small><code>0x004</code></small></td><td align="center" valign="middle"><small><code>prio</code></small></td><td align="center" valign="middle"><small>priority per source</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x1000</code></small></td><td align="center" valign="middle"><small><code>pending</code></small></td><td align="center" valign="middle"><small>pending bits, driven by hardware, indexed by interrupt id</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x1080</code></small></td><td align="center" valign="middle"><small><code>pending_set_lo</code></small></td><td align="center" valign="middle"><small>software pending set bits 31..0 (write 1 to set)</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x1084</code></small></td><td align="center" valign="middle"><small><code>pending_set_hi</code></small></td><td align="center" valign="middle"><small>software pending set bits 63..32 (write 1 to set)</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x10C0</code></small></td><td align="center" valign="middle"><small><code>trig_mode_lo</code></small></td><td align="center" valign="middle"><small>trigger mode bits 31..0 (0=level, 1=rising-edge)</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x10C4</code></small></td><td align="center" valign="middle"><small><code>trig_mode_hi</code></small></td><td align="center" valign="middle"><small>trigger mode bits 63..32 (0=level, 1=rising-edge)</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x2000</code></small></td><td align="center" valign="middle"><small><code>enable</code></small></td><td align="center" valign="middle"><small>enable bits per context, indexed by interrupt id</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x200000</code></small></td><td align="center" valign="middle"><small><code>thresh</code></small></td><td align="center" valign="middle"><small>priority threshold per context</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x200004</code></small></td><td align="center" valign="middle"><small><code>claim</code></small></td><td align="center" valign="middle"><small>read claims the highest priority pending source, write completes it</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x3FFFF4</code></small></td><td align="center" valign="middle"><small><code>arch_id</code></small></td><td align="center" valign="middle"><small>architecture identifier</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x3FFFF8</code></small></td><td align="center" valign="middle"><small><code>cap</code></small></td><td align="center" valign="middle"><small>hardware capability mask</small></td></tr>
<tr><td align="center" valign="middle"><small><code>0x3FFFFC</code></small></td><td align="center" valign="middle"><small><code>version</code></small></td><td align="center" valign="middle"><small>IP revision identifier</small></td></tr>
</table>
</div>

</details>

<hr>

<h3>Usage</h3>

```console
$ ran lint aplic
$ ran test aplic
$ ran export aplic -f rdl
```

<hr>

<h3>License</h3>

Licensed under [MIT](LICENSE-MIT), [Apache-2.0](LICENSE-APACHE), or [MulanPSL-2.0](LICENSE-MULAN).

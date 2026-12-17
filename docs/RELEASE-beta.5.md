# ZATCA TLS Compatibility Tool — v1.0.0-beta.5

The only functional UI change in this release is the English attribution **Developed by Ahmed Al-Sanaani** in the header of both Arabic and English interfaces. The header measures the additional line to prevent clipping. The name, colors, layout, buttons, and offline relay engine are otherwise unchanged.

Download **ZATCA-TLS-Compatibility-Tool.exe**, verify its SHA-256 using SHA256SUMS.txt, close the previous EXE and open the new one. No reinstallation or certificate renewal is required for this UI-only update. The EXE remains unsigned.

The new layout and exact English attribution are checked in 120 language, viewport, DPI-equivalent and status cases. CI compares the runtime files against [the beta.4 release](https://github.com/alsnaani/zatca-legacy-tls-bridge/releases/tag/v1.0.0-beta.4), whose [Windows Server 2022 integration lifecycle passed](https://github.com/alsnaani/zatca-legacy-tls-bridge/actions/runs/50031833285). No new live lifecycle is necessary for this attribution-only change.

**Independent beta software — not official ZATCA software.** Physical testing of the automated installation on Server 2012 R2, actual reboot and real invoice POST remain pending. Only the local TLS certificate is renewed, not CSID.

## العربية

إضافة عبارة **Developed by Ahmed Al-Sanaani** بالإنجليزية أعلى الواجهتين فقط. لم يتغير محرك الربط ولا إعداداته. أغلق البرنامج القديم وافتح EXE الجديد؛ لا حاجة لإعادة التثبيت.

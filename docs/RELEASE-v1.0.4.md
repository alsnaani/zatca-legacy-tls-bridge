# ZATCA TLS Compatibility Tool — v1.0.4

DNS compatibility maintenance release by **Ahmed Al-Sanaani — أحمد الصنعاني**.

A field report on Windows Server 2012 R2 (PowerShell 4.0) confirmed that Windows could resolve the Fatoora hostname using IPv6-advertised DNS but had no configured IPv4 DNS. The existing IPv4 default gateway also answered DNS correctly. v1.0.3 rejected this network during preflight.

- Preserve the original configured IPv4 DNS priority. If no configured IPv4 resolver answers, try existing IPv4 default gateways only, verifying the exact gateway hostname returns public A records before use.
- Handle both legacy QueryType/IP4Address and modern Type/IPAddress answer properties; reject invalid or non-public results.
- The selected resolver belongs to the local Nginx relay only. No Windows adapter, IP, DNS, gateway or routing setting is changed, and no external DNS service is hardcoded.
- Keep the hostname-based upstream, 60-second resolver cache, certificate/hostname verification, and the previous certificate and startup task protections.
- New offline regression tests simulate the reported configuration and DNS address changes, priority, private and failed DNS results.
- Existing Nginx and OpenSSL packages are unchanged. See dependency review in docs/DEPENDENCIES.md.

Download **ZATCA-TLS-Compatibility-Tool.exe**, verify its SHA256, pause invoice synchronization, and run as administrator. The previous failure during preflight did not install a relay or change the network. Existing working installations do not need to be removed for this DNS fix. If a previous managed installation needs engine updates, follow the maintenance instructions.

The EXE remains unsigned. The hosted integration lab runs on Server 2022 and does not replace testing this specific Server 2012 R2 network. No production invoice POST or full OS reboot is claimed. Networks where no configured IPv4 DNS or IPv4 gateway can answer DNS still fail closed.

## العربية

يعالج الإصدار 1.0.4 الحالة التي يكون فيها DNS معلنًا عبر IPv6 فقط، لكن البوابة الافتراضية الحالية عبر IPv4 تعمل كخادم DNS. يتم اختبار البوابة واستخدامها داخل الوسيط فقط. لا يتم تغيير IP أو DNS أو كروت الشبكة أو إعدادات الراوتر، ولا تثبيت IP ثابت للهيئة، ولا تغيير برنامج الفوترة. تبقى الشهادات والتحقق الأمني والتشغيل التلقائي كما كانت.

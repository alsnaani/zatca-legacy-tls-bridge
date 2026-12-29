# ZATCA TLS Compatibility Tool — v1.0.5

Maintenance release by **Ahmed Al-Sanaani — أحمد الصنعاني**.

A follow-up field report on Windows Server 2012 R2 with PowerShell 4.0 showed v1.0.4 failing before installation: the NetTCPIP module could not autoload for Get-NetRoute.

- Replace modern network enumeration cmdlets with read-only WMI and .NET NetworkInterface discovery. Either can supply the existing DNS and default gateway addresses if the other fails.
- Deduplicate candidates, prefer configured IPv4 DNS, and use only an existing gateway that returns public A records for the exact ZATCA hostname. No adapter, IP, DNS, gateway or route settings are changed.
- Preserve dynamic upstream hostname resolution, TLS certificate/hostname verification, restricted relay routes, startup task checks and certificate renewal. No dependency versions changed.
- New offline regression tests simulate unavailable modules/providers, legacy DNS results, duplicate candidates, and rejected unsafe results. The hosted release tests the normal Windows lifecycle and scheduler recovery.

Download the unsigned standalone EXE, verify its SHA256 and run as administrator with invoice synchronization paused. A failure at the reported preflight stage does not install a relay or change the network. The direct DNS query still requires working Windows DNS resolution; no arbitrary public resolver is substituted. Target Server 2012 R2 field retest remains required. Hosted tests use Server 2022 and do not claim a production invoice POST or full OS reboot.

## العربية

يعالج الإصدار 1.0.5 تعذر تحميل NetTCPIP أثناء فحص الربط في Windows Server 2012 R2، باستخدام WMI و.NET لقراءة DNS والبوابة الافتراضية الحالية. يتم فحص استجابة DNS قبل قبولها بدون تغيير إعدادات الشبكة أو إضعاف التحقق من الشهادة. لا يحتاج المستخدم لتغيير IP أو إصلاح NetTCPIP لهذا السبب.

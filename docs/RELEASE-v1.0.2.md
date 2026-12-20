# ZATCA TLS Compatibility Tool — v1.0.2

Maintenance release of the independent MIT-licensed project developed by **Ahmed Al-Sanaani — أحمد الصنعاني**.

A field report on Windows Server 2012 R2 (build 9600, PowerShell 4.0) confirmed successful verified ZATCA HTTPS and successful registration through ScheduledTasks, followed by rejection of the registered startup-task settings in v1.0.1. The exact divergent setting was not recorded by that release.

- Validate the registered task using Task Scheduler XML and documented defaults. Duration comparison recognizes equivalent zero-duration formats while rejecting finite timeouts.
- Report each actual boot trigger, enabled flag, on-demand start, timeout, concurrency and restart setting.
- If a newly created task fails validation, verify it is the intended stopped task, remove only that task, and retry through native `schtasks.exe`. No forced overwrite or removal of pre-existing unrelated tasks.
- Retain safe incomplete-installation recovery, certificate validation, invoice endpoint allowlist, local-only listener, user consent and privacy protections.

Download **ZATCA-TLS-Compatibility-Tool.exe**, verify its SHA-256, close old installer windows, pause invoice synchronization, and run as administrator. A working old installation does not need reinstallation. If a failure persists, use Copy details and send a reviewed/redacted diagnostic to [alsnaani@gmail.com](mailto:alsnaani@gmail.com).

Hosted regression tests verify the normal lifecycle plus a deliberately incorrect newly registered task, its safe replacement with the native scheduler, HTTPS GET, local certificate renewal, task restart and uninstall. Retesting on the affected physical/virtual server is required; this is not a ZATCA certification. No actual OS reboot or real invoice POST is claimed. The EXE remains unsigned.

## العربية

إصلاح مرحلة التحقق من إعدادات مهمة التشغيل بعد نجاح تسجيلها على Windows Server 2012 R2. أصبح التحقق يعتمد على XML ومعنى مدة التشغيل بدل مطابقة النص، ويعرض تفاصيل الإعدادات. إذا كانت المهمة المنشأة حديثًا غير مطابقة، تُستبدل بطريقة آمنة عبر schtasks.exe بعد التحقق من هويتها وتوقفها. لا تُستبدل المهام السابقة، ولا يلزم إعادة تثبيت الربط العامل. الأداة مشروع مستقل وليست تابعة للهيئة.

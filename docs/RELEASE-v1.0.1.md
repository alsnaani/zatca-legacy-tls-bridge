# ZATCA TLS Compatibility Tool — v1.0.1

Maintenance release of the independent MIT-licensed project developed by **Ahmed Al-Sanaani — أحمد الصنعاني**.

Addresses two field reports: an early leftover installation folder missing state.json and an "Element not found" failure after verified HTTPS connectivity. The exact source of the second field error is not yet confirmed.

- Safe recovery of eligible interrupted setups after explicit agreement, with the original protected folder preserved as a backup.
- Native schtasks.exe registration fallback, with boot trigger, SYSTEM identity, and supervisor settings; no forced overwrite.
- Detailed operation phase, error ID, HRESULT, source line and Windows version in diagnostics.
- Existing managed installations are not overwritten. If the old release works, no reinstallation is required.
- The loopback relay, verified upstream TLS, original allowed endpoints, consent, and privacy protections remain in place.

Download **ZATCA-TLS-Compatibility-Tool.exe**, verify its SHA-256, close any previous setup window, pause invoice synchronization and run as administrator. If the UI shows recovery available, confirm the backup/reinstall prompt. If it refuses recovery, copy the diagnostics and contact [alsnaani@gmail.com](mailto:alsnaani@gmail.com); do not manually delete certificates or tasks.

The GitHub-hosted tests cover the normal lifecycle and a simulated interrupted setup, forced provider failure, native task registration, certificate renewal and removal. Retest both affected Windows Server 2012 R2 servers; this is not yet an independently verified fix on those exact machines. No actual OS reboot, real invoice POST or certification by ZATCA is claimed. The EXE remains unsigned.

## العربية

تحديث لمعالجة بقايا التثبيت غير المكتمل وحالات فشل مكوّن تسجيل مهمة بدء التشغيل. يتيح استعادة آمنة بعد موافقة المستخدم مع حفظ المجلد السابق، ويضيف مسار schtasks.exe البديل والتشخيص المفصل. إذا كان الربط يعمل لديك فلا حاجة لإعادة التثبيت. جرّبه على السيرفرين المتأثرين وأرسل تفاصيل الخطأ بعد مراجعتها إلى بريد الدعم الفني. الأداة مشروع مستقل وليست تابعة للهيئة.

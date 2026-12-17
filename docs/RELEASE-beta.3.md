# Readable bilingual GUI — v1.0.0-beta.3

Fixes the clipping reported in beta.2: measured text heights, readable Tahoma fonts, explicit DPI-aware device-pixel layout, scrollable content at small window sizes, adaptive action columns, Arabic RTL text and English layouts without Win32 mirroring. Tests cover 96/120/144/192 DPI-equivalent scaling, three viewport sizes and five status messages for both languages. These are simulated scaling/layout tests on a hosted Windows Server 2022 runner, not a physical test of every display.

Download **ZATCA-Legacy-TLS-Bridge.exe**, verify its SHA-256 using SHA256SUMS.txt, then double-click and approve elevation. The offline EXE contains the same pinned dependencies and relay engine. It is not Authenticode-signed. No changes were made to the engine, routing or certificate handling in this version. Developer: **Ahmed Al-Sanaani — أحمد الصنعاني**.

If the older EXE is open, close it before starting the new EXE. You do not need to uninstall or reinstall a managed bridge just to use the new interface. The portable ZIP/Setup.cmd remains available. Review the earlier [beta.2 notes](https://github.com/alsnaani/zatca-legacy-tls-bridge/releases/tag/v1.0.0-beta.2) for setup details and third-party licenses.

**Experimental:** real Server 2012 R2 compatibility, actual reboot and invoice POST remain unverified. Only the local TLS certificate is renewed, not CSID. Pause invoice synchronization during modifications and take a backup. This is an independent project, not an official ZATCA or Microsoft product.

## العربية

إصلاح مشكلة قصّ الكتابة في النسخة السابقة. الخط أكبر وأوضح، وتتكيّف مساحة الأزرار والنصوص مع حجم النافذة ودقة الشاشة. يمكن تكبير النافذة أو التمرير في الشاشات الصغيرة. أغلق EXE السابق وشغّل الملف الجديد مباشرة؛ لا حاجة لإزالة الربط المثبّت أو إعادة تثبيته لمجرد تحديث الواجهة. لا تزال النسخة تجريبية حتى اختبار السيرفر القديم فعلياً.

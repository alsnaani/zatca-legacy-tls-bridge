# ZATCA TLS Compatibility Tool — v1.0.0

First stable release of the independent open-source project, developed by **Ahmed Al-Sanaani — أحمد الصنعاني**. The maintainer reports successful testing on three Windows Server 2012 R2 installations. The current release retains the tested beta.6 relay engine and its legacy-compatible port-owner verification.

## Download and support

Download **ZATCA-TLS-Compatibility-Tool.exe**, verify its SHA-256 using SHA256SUMS.txt, then open it on the target server and approve elevation. The offline EXE contains the pinned vendor dependencies. No reinstallation is required to use the updated UI on a working managed installation.

- Clean Arabic and English interface, v1.0.0 without beta or hosted test-OS labels.
- **Copy details / نسخ الخطأ** copies the operation log, version and reported Windows version to the local clipboard.
- **Support:** [alsnaani@gmail.com](mailto:alsnaani@gmail.com). Click the support email to open a draft, review/redact the copied details, paste and send manually. No automatic log upload or transmission.
- Retains earlier setup, status, connection test, repair, local TLS renewal, uninstall and SYSTEM startup features.

**Independent compatibility tool, not official ZATCA software.** This stable project release is not a certification of all Windows builds or invoice compliance. The EXE is unsigned. Hosted lifecycle tests verify an HTTPS diagnostic GET (405), not a real invoice POST; actual reboot, automatic expiry-based renewal and clearance acceptance remain to be independently verified. Do not include customer invoices, credentials, CSID secrets, private keys or taxpayer identifiers in support messages. See [validation](https://github.com/alsnaani/zatca-legacy-tls-bridge/blob/main/docs/VALIDATION.md) and [security guidance](https://github.com/alsnaani/zatca-legacy-tls-bridge/blob/main/SECURITY.md).

## العربية

الإصدار المستقر الأول من **أداة توافق الربط مع هيئة الزكاة**، تطوير أحمد الصنعاني. أضيف زر **نسخ الخطأ** وبريد الدعم **alsnaani@gmail.com**. راجع تفاصيل الخطأ واحذف البيانات الحساسة قبل لصقها في البريد وإرسالها. لا يتم إرسال أي سجل تلقائيًا. حُذفت عبارة الإصدار التجريبي ونظام الاختبار من الواجهة، ولم يتغير محرك الربط.

المشروع مستقل وغير تابع للهيئة. لا حاجة إلى إعادة تثبيت الربط للمستخدمين الذين يعمل لديهم الإصدار السابق.

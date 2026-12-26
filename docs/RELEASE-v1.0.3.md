# ZATCA TLS Compatibility Tool — v1.0.3

Maintenance and security-review release of the independent MIT-licensed project developed by **Ahmed Al-Sanaani — أحمد الصنعاني**.

- Durable, atomic state and maintenance configuration writes, retaining the previous complete file on a failed replacement.
- Safer certificate creation, renewal and removal: verify trust removal, retain recovery files if cleanup cannot be verified, and verify restored TLS before deleting a failed renewal's candidate certificate.
- Installation rollback refuses to remove a scheduled task whose successful creation was not confirmed by this invocation.
- Verify and status better distinguish a running process from a valid startup task, trusted local certificate and managed hostname mapping.
- Release gate verifies the pinned Nginx archive with the official detached PGP signature. OpenSSL MSI verification and the existing signed-binary checks remain enabled.
- New offline fault-injection tests cover atomic state writes and failed renewal recovery.

**Dependencies:** Nginx 1.31.11 and the official signed OpenSSL Windows 4.1.1 MSI remain pinned. OpenSSL issued additional advisories on 22 December; the official Windows installer repository had not yet published a replacement as of 26 December. See [dependency review](docs/DEPENDENCIES.md). Do not use unofficial binaries.

**Upgrade:** existing installations are not silently replaced or restarted when the new EXE is opened. Schedule a maintenance window, back up/snapshot, pause invoice synchronization, remove the managed old installation, install the new one, verify normal invoice processing and perform a planned reboot test. Verify the SHA256 before execution.

The executable is **unsigned**. No antivirus exclusions, security-product changes, or inspection bypass are implemented. Antivirus detection must be investigated independently; this release does not claim Kaspersky approval or a false-positive verdict. The hosted lab is not a real Server 2012 R2 reboot or actual invoice/CSID test.

## العربية

إصدار صيانة ومراجعة أمنية: تحسين حفظ الحالة، والتراجع عند فشل التثبيت أو تجديد الشهادة المحلية، والتحقق من حالة الربط ومهمة التشغيل، وإضافة تحقق من توقيع Nginx لدى بناء الإصدار. الواجهة العربية والإنجليزية كما هي، ولا تغيير في إعدادات برامج الحماية أو بيانات الفواتير أو شهادة CSID.

للترقية على سيرفر يعمل بالفعل: خذ نسخة احتياطية وحدد فترة صيانة، أوقف المزامنة مؤقتًا، أزل الربط المُدار القديم ثم ثبّت الجديد واختبره. لا يُعد هذا تحديثًا رسميًا لنظام Windows أو اعتمادًا من الهيئة أو Kaspersky.

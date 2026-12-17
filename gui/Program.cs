using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Text;
using System.Threading.Tasks;
using System.Windows.Forms;

[assembly: AssemblyTitle("ZATCA Legacy TLS Bridge")]
[assembly: AssemblyDescription("Independent local TLS compatibility bridge manager")]
[assembly: AssemblyCompany("Ahmed Mohammed Ali Al-Sanaani")]
[assembly: AssemblyCopyright("Copyright (c) 2026 Ahmed Mohammed Ali Al-Sanaani")]
[assembly: System.Runtime.Versioning.TargetFramework(".NETFramework,Version=v4.5.1")]
[assembly: AssemblyProduct("ZATCA Legacy TLS Bridge")]
[assembly: AssemblyVersion("1.0.0.2")]
[assembly: AssemblyFileVersion("1.0.0.2")]

internal static class Program
{
    [STAThread]
    static int Main(string[] args)
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        try {
            if (!Environment.Is64BitOperatingSystem || !new WindowsPrincipal(WindowsIdentity.GetCurrent()).IsInRole(WindowsBuiltInRole.Administrator))
                throw new InvalidOperationException("Run the x64 application as Administrator.");
            using (var payload = new EmbeddedPayload())
            using (var form = new Manager(payload)) {
                if (args.Length == 1 && args[0] == "--self-test") {
                    form.TestLayout();
                    return 0;
                }
                if (args.Length != 0) throw new ArgumentException("Unsupported argument.");
                Application.Run(form);
            }
            return 0;
        } catch (Exception ex) {
            if (args.Length == 1 && args[0] == "--self-test") return 1;
            MessageBox.Show(ex.Message, "ZATCA Legacy TLS Bridge", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}

internal sealed class EmbeddedPayload : IDisposable
{
    public readonly string Folder;
    public EmbeddedPayload()
    {
        // Fresh, randomly named admin-only directory under Program Files. Do not execute code from a user-writable TEMP/download directory.
        Folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "ZATCA-UI-" + Guid.NewGuid().ToString("N"));
        var acl = new DirectorySecurity();
        acl.SetAccessRuleProtection(true, false);
        var admin = new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid, null);
        var system = new SecurityIdentifier(WellKnownSidType.LocalSystemSid, null);
        acl.SetOwner(admin);
        foreach (var sid in new[] { admin, system })
            acl.AddAccessRule(new FileSystemAccessRule(sid, FileSystemRights.FullControl, InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit, PropagationFlags.None, AccessControlType.Allow));
        if (Directory.Exists(Folder)) throw new IOException("Unexpected staging directory.");
        Directory.CreateDirectory(Folder, acl);
        try {
            using (Stream stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("ZatcaPayload"))
            using (var zip = new ZipArchive(stream, ZipArchiveMode.Read)) {
                var files = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                foreach (var entry in zip.Entries) {
                    var path = entry.FullName.Replace('\\', '/');
                    if (path.EndsWith("/", StringComparison.Ordinal)) continue;
                    if (!Allowed(path) || !files.Add(path)) throw new IOException("Invalid embedded resource entry.");
                    string dest = Path.Combine(Folder, path.Replace('/', Path.DirectorySeparatorChar));
                    Directory.CreateDirectory(Path.GetDirectoryName(dest));
                    using (var input = entry.Open())
                    using (var output = new FileStream(dest, FileMode.CreateNew, FileAccess.Write, FileShare.None)) input.CopyTo(output);
                }
                foreach (string required in new[] {"Relay.ps1", "payload/nginx.exe", "payload/OpenSSL-x64-hybridCRT-4.1.1.msi", "payload/globalsign-r46.pem", "licenses/LICENSE", "licenses/OpenSSL-Windows-installer-license.rtf"})
                    if (!files.Contains(required)) throw new IOException("Missing embedded resource: " + required);
            }
        } catch { Dispose(); throw; }
    }
    static bool Allowed(string path)
    {
        return path == "Relay.ps1" || path == "payload/nginx.exe" || path == "payload/OpenSSL-x64-hybridCRT-4.1.1.msi" || path == "payload/globalsign-r46.pem" ||
            path == "licenses/LICENSE" || path == "licenses/OpenSSL.LICENSE" || path == "licenses/PCRE.LICENCE" || path == "licenses/zlib.LICENSE" || path == "licenses/OpenSSL-Windows-installer-license.rtf";
    }
    public void Dispose() { try { Directory.Delete(Folder, true); } catch { /* No private key or customer data is staged here. */ } }
}

internal sealed class Result
{
    public int ExitCode;
    public string Output;
}

internal sealed class Manager : Form
{
    private readonly EmbeddedPayload payload;
    private readonly Dictionary<string, Button> buttons = new Dictionary<string, Button>();
    private readonly Label heading, subtitle, status, expiry, warning, diagnosticTitle, footer;
    private readonly Button language, clear, about;
    private readonly RichTextBox log;
    private readonly ProgressBar progress;
    private readonly TableLayoutPanel root, actionGrid;
    private bool arabic = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "ar";
    private bool busy;
    private string state = "Unknown", expires = "";
    private readonly Color navy = Color.FromArgb(21, 43, 61), green = Color.FromArgb(0, 115, 102), ink = Color.FromArgb(22, 38, 49), muted = Color.FromArgb(85, 100, 111);

    public Manager(EmbeddedPayload payload)
    {
        this.payload = payload;
        Font = new Font("Segoe UI", 10);
        Text = "ZATCA Legacy TLS Bridge";
        StartPosition = FormStartPosition.CenterScreen;
        ClientSize = new Size(850, 690);
        MinimumSize = new Size(760, 630);
        BackColor = Color.FromArgb(239, 244, 246);
        AutoScaleMode = AutoScaleMode.Dpi;

        root = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 7, Padding = new Padding(18), BackColor = BackColor };
        root.RowStyles.Add(new RowStyle(SizeType.Absolute, 90));
        root.RowStyles.Add(new RowStyle(SizeType.Absolute, 81));
        root.RowStyles.Add(new RowStyle(SizeType.Absolute, 70));
        root.RowStyles.Add(new RowStyle(SizeType.Absolute, 122));
        root.RowStyles.Add(new RowStyle(SizeType.Absolute, 36));
        root.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        root.RowStyles.Add(new RowStyle(SizeType.Absolute, 45));
        Controls.Add(root);

        var header = new TableLayoutPanel { Dock = DockStyle.Fill, BackColor = navy, Padding = new Padding(15, 8, 15, 8), ColumnCount = 2, RowCount = 2 };
        header.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100)); header.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 96));
        heading = LabelOf(17, Color.White, true); subtitle = LabelOf(9, Color.FromArgb(204, 221, 229), false);
        header.Controls.Add(heading, 0, 0); header.Controls.Add(subtitle, 0, 1);
        language = new Button { Dock = DockStyle.Fill, BackColor = Color.FromArgb(54, 81, 100), ForeColor = Color.White, FlatStyle = FlatStyle.Flat, Margin = new Padding(6) };
        language.FlatAppearance.BorderSize = 0; header.Controls.Add(language, 1, 0); header.SetRowSpan(language, 2);
        language.Click += delegate { arabic = !arabic; Translate(); };
        root.Controls.Add(header, 0, 0);

        var stat = new TableLayoutPanel { Dock = DockStyle.Fill, BackColor = Color.White, Padding = new Padding(14, 5, 14, 5), ColumnCount = 1, RowCount = 2 };
        status = LabelOf(15, ink, true); expiry = LabelOf(10, muted, false);
        stat.Controls.Add(status, 0, 0); stat.Controls.Add(expiry, 0, 1); root.Controls.Add(stat, 0, 1);
        warning = LabelOf(10, muted, false); warning.Padding = new Padding(6, 3, 6, 3); root.Controls.Add(warning, 0, 2);

        actionGrid = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 3, RowCount = 2 };
        for (int i = 0; i < 3; i++) actionGrid.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100f/3));
        actionGrid.RowStyles.Add(new RowStyle(SizeType.Percent, 50)); actionGrid.RowStyles.Add(new RowStyle(SizeType.Percent, 50));
        int pos = 0;
        foreach (string mode in new[] {"Install", "Verify", "Status", "Repair", "Renew", "Remove"}) {
            string key = mode;
            var b = new Button { Dock = DockStyle.Fill, Margin = new Padding(5), FlatStyle = FlatStyle.Flat, Font = new Font("Segoe UI", 10, FontStyle.Bold), BackColor = key == "Install" ? green : Color.White, ForeColor = key == "Install" ? Color.White : key == "Remove" ? Color.Maroon : ink };
            b.FlatAppearance.BorderColor = Color.FromArgb(205, 217, 222);
            b.Click += async delegate { await Perform(key); };
            buttons[key] = b; actionGrid.Controls.Add(b, pos % 3, pos / 3); pos++;
        }
        root.Controls.Add(actionGrid, 0, 3);
        var logHeader = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2, RowCount = 1 };
        logHeader.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100)); logHeader.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 100));
        diagnosticTitle = LabelOf(11, ink, true); clear = new Button { Dock = DockStyle.Fill, FlatStyle = FlatStyle.Flat, BackColor = Color.White };
        clear.Click += delegate { log.Clear(); };
        logHeader.Controls.Add(diagnosticTitle, 0, 0); logHeader.Controls.Add(clear, 1, 0); root.Controls.Add(logHeader, 0, 4);
        log = new RichTextBox { Dock = DockStyle.Fill, ReadOnly = true, BackColor = Color.White, ForeColor = ink, Font = new Font("Consolas", 10), BorderStyle = BorderStyle.FixedSingle, DetectUrls = false, RightToLeft = RightToLeft.No };
        root.Controls.Add(log, 0, 5);
        var bottom = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2, RowCount = 2 };
        bottom.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,100)); bottom.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,100));
        bottom.RowStyles.Add(new RowStyle(SizeType.Absolute, 8)); bottom.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        progress = new ProgressBar { Dock = DockStyle.Fill, Style = ProgressBarStyle.Marquee, MarqueeAnimationSpeed = 0, Visible = false };
        footer = LabelOf(9, muted, false); bottom.Controls.Add(progress, 0, 0); bottom.SetColumnSpan(progress, 2); bottom.Controls.Add(footer, 0, 1);
        about = new Button { Dock = DockStyle.Fill, FlatStyle = FlatStyle.Flat, BackColor = Color.White, Margin = new Padding(3) };
        about.Click += delegate { ShowAbout(); }; bottom.Controls.Add(about,1,1); root.Controls.Add(bottom, 0, 6);
        Translate();
        Shown += async delegate { await Perform("Status"); };
        FormClosing += delegate(object sender, FormClosingEventArgs e) { if (busy) { e.Cancel = true; MessageBox.Show(this, T("Please wait for the operation to finish.", "يرجى الانتظار حتى تنتهي العملية.")); } };
    }

    private Label LabelOf(float size, Color color, bool bold) { return new Label { Dock = DockStyle.Fill, ForeColor = color, Font = new Font("Segoe UI", size, bold ? FontStyle.Bold : FontStyle.Regular), TextAlign = ContentAlignment.MiddleLeft, AutoEllipsis = true }; }
    private string T(string en, string ar) { return arabic ? ar : en; }
    private void Translate()
    {
        RightToLeft = arabic ? RightToLeft.Yes : RightToLeft.No;
        RightToLeftLayout = arabic;
        foreach (var label in new[] {heading, subtitle, status, expiry, warning, diagnosticTitle, footer})
            label.TextAlign = arabic ? ContentAlignment.MiddleRight : ContentAlignment.MiddleLeft;
        heading.Text = T("ZATCA Legacy TLS Bridge", "جسر تشفير الفوترة الإلكترونية");
        subtitle.Text = T("Independent compatibility tool  •  v1.0.0-beta.2", "أداة توافق مستقلة  •  v1.0.0-beta.2");
        language.Text = T("العربية", "English");
        buttons["Install"].Text = T("Install bridge", "تثبيت الربط");
        buttons["Verify"].Text = T("Test connection", "فحص الربط");
        buttons["Status"].Text = T("Refresh status", "تحديث الحالة");
        buttons["Repair"].Text = T("Repair / restart", "إصلاح وإعادة التشغيل");
        buttons["Renew"].Text = T("Renew TLS certificate", "تجديد شهادة TLS");
        buttons["Remove"].Text = T("Uninstall bridge", "إزالة الربط");
        warning.Text = T("Local relay only. Certificate validation stays enabled. This does not renew the ZATCA CSID. Pause invoice synchronization during changes.", "الوسيط محلي فقط، والتحقق من الشهادات مفعّل. لا تجدد الأداة شهادة CSID الخاصة بالهيئة. أوقف مزامنة الفواتير أثناء التغييرات.");
        diagnosticTitle.Text = T("Operation details (engine output)", "تفاصيل العملية (مخرجات المحرك)");
        clear.Text = T("Clear", "مسح");
        about.Text = T("About", "حول البرنامج");
        footer.Text = T("Experimental • Server 2012 R2 x64 target • Tested on Server 2022", "إصدار تجريبي • يستهدف Server 2012 R2 x64 • اختُبر على Server 2022");
        log.RightToLeft = RightToLeft.No;
        UpdateState();
    }
    private void ShowAbout()
    {
        using (var dialog = new Form { Text = T("About this project", "حول المشروع"), StartPosition = FormStartPosition.CenterParent, FormBorderStyle = FormBorderStyle.FixedDialog, MaximizeBox = false, MinimizeBox = false, ClientSize = new Size(460, 225), Font = Font, RightToLeft = arabic ? RightToLeft.Yes : RightToLeft.No, RightToLeftLayout = arabic }) {
            var panel = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 4, Padding = new Padding(16) };
            panel.RowStyles.Add(new RowStyle(SizeType.Absolute,42)); panel.RowStyles.Add(new RowStyle(SizeType.Absolute,72)); panel.RowStyles.Add(new RowStyle(SizeType.Absolute,38)); panel.RowStyles.Add(new RowStyle(SizeType.Percent,100));
            var title = LabelOf(14,ink,true); title.Text="ZATCA Legacy TLS Bridge";
            var details = LabelOf(10,muted,false);
            details.Text = T("Developer: Ahmed Mohammed Ali Al-Sanaani\r\nVersion: 1.0.0-beta.2 • MIT • Independent project", "المطور: أحمد محمد علي الصنعاني\r\nالإصدار: 1.0.0-beta.2 • MIT • مشروع مستقل");
            var link = new LinkLabel { Dock = DockStyle.Fill, Text = T("Project source and support on GitHub", "الكود المصدري والدعم على GitHub"), TextAlign = ContentAlignment.MiddleCenter };
            link.LinkClicked += delegate { try { Process.Start("https://github.com/alsnaani/zatca-legacy-tls-bridge"); } catch (Exception ex) { MessageBox.Show(dialog,ex.Message); } };
            var close = new Button { Text=T("Close","إغلاق"), Dock=DockStyle.Fill, DialogResult=DialogResult.OK };
            panel.Controls.Add(title,0,0); panel.Controls.Add(details,0,1); panel.Controls.Add(link,0,2); panel.Controls.Add(close,0,3); dialog.Controls.Add(panel); dialog.AcceptButton=close;
            dialog.ShowDialog(this);
        }
    }
    private void UpdateState()
    {
        string message;
        switch (state) {
            case "Absent": message = T("Ready to install", "جاهز للتثبيت"); break;
            case "Running": message = T("Relay and startup task running", "الوسيط ومهمة بدء التشغيل يعملان"); break;
            case "Conflict": message = T("Existing port / hostname configuration", "تعارض مع إعداد منفذ أو اسم نطاق سابق"); break;
            case "Attention": message = T("Installed — attention required", "مثبّت — يحتاج إلى مراجعة"); break;
            default: message = T("Status not verified", "لم تُتحقق الحالة"); break;
        }
        status.Text = busy ? T("Operation in progress…", "جارٍ تنفيذ العملية…") : message;
        status.ForeColor = state == "Running" && !busy ? green : ink;
        expiry.Text = String.IsNullOrEmpty(expires) ? T("Local certificate expiry: —", "انتهاء الشهادة المحلية: —") : T("Local certificate expiry: ", "انتهاء الشهادة المحلية: ") + expires;
        progress.Visible = busy; progress.MarqueeAnimationSpeed = busy ? 35 : 0;
        foreach (var b in buttons.Values) b.Enabled = !busy;
        buttons["Install"].Enabled = !busy && state == "Absent";
        bool installed = state == "Running" || state == "Attention";
        foreach (string mode in new[] {"Verify","Repair","Renew","Remove"}) buttons[mode].Enabled = !busy && installed;
    }
    private bool Confirm(string mode)
    {
        string message;
        switch (mode) {
            case "Install": message = T("Install the loopback HTTPS relay, trust its locally generated certificate for gw-fatoora.zatca.gov.sa, modify hosts, and create a SYSTEM startup task? Other paths on that hostname will be blocked. Take a backup and pause invoice synchronization first. This does not renew CSID.", "هل توافق على تثبيت وسيط HTTPS محلي، وإضافة شهادة محلية موثوقة للنطاق gw-fatoora.zatca.gov.sa، وتعديل ملف hosts، وإنشاء مهمة تشغيل بصلاحية SYSTEM؟ ستُحظر المسارات الأخرى على هذا النطاق. خذ نسخة احتياطية وأوقف المزامنة أولاً. لا يتم تجديد CSID."); break;
            case "Repair": message = T("Repair or restart the managed relay? Pause invoice synchronization first.", "إصلاح أو إعادة تشغيل الوسيط المُدار؟ أوقف مزامنة الفواتير أولاً."); break;
            case "Renew": message = T("Renew the local TLS certificate (not CSID)? Pause invoice synchronization first.", "تجديد شهادة TLS المحلية (وليست CSID)؟ أوقف مزامنة الفواتير أولاً."); break;
            case "Remove": message = T("Remove the managed relay, local trust and hosts entry? Direct TLS may still fail. Pause invoice synchronization first.", "إزالة الوسيط المُدار والثقة المحلية ومدخل hosts؟ قد يفشل الربط المباشر. أوقف المزامنة أولاً."); break;
            default: return true;
        }
        return MessageBox.Show(this, message, T("Confirm changes", "تأكيد التغييرات"), MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2, arabic ? MessageBoxOptions.RtlReading | MessageBoxOptions.RightAlign : 0) == DialogResult.Yes;
    }
    private async Task Perform(string mode)
    {
        if (busy || !Confirm(mode)) return;
        busy = true; UpdateState();
        try {
            if (mode != "Status") {
                log.AppendText("\r\n" + DateTime.Now.ToString("HH:mm:ss") + " — " + buttons[mode].Text + "\r\n");
                Result result = await Task.Run(() => Run(mode));
                log.AppendText(result.Output + "\r\n");
                log.AppendText(result.ExitCode == 0 ? T("Operation completed.\r\n", "اكتملت العملية.\r\n") : T("Operation failed. Review details above.\r\n", "فشلت العملية. راجع التفاصيل أعلاه.\r\n"));
            }
            Result snapshot = await Task.Run(() => Run("Status"));
            state = "Unknown"; expires = "";
            foreach (string line in snapshot.Output.Split(new[] {'\r','\n'}, StringSplitOptions.RemoveEmptyEntries)) {
                if (!line.StartsWith("STATE|", StringComparison.Ordinal)) continue;
                string[] fields = line.Split('|');
                if (fields.Length != 3) continue;
                state = fields[1];
                DateTime date;
                if (DateTime.TryParse(fields[2], CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out date)) expires = date.ToString("yyyy-MM-dd HH:mm");
            }
            if (snapshot.ExitCode != 0) { state = "Unknown"; log.AppendText(snapshot.Output + "\r\n"); }
            if (state == "Conflict") log.AppendText(T("Existing port 443, hosts mapping or task detected. Existing configuration was not changed.\r\n", "يوجد تعارض في منفذ 443 أو ملف hosts أو المهمة. لم تُعدّل الإعدادات السابقة.\r\n"));
        } catch (Exception ex) { state = "Unknown"; log.AppendText(ex.Message + "\r\n"); }
        finally { busy = false; UpdateState(); log.SelectionStart = log.TextLength; log.ScrollToCaret(); }
    }
    private Result Run(string mode)
    {
        var info = new ProcessStartInfo {
            FileName = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe"),
            Arguments = "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File \"" + Path.Combine(payload.Folder, "Relay.ps1") + "\" -Mode " + mode + ((mode == "Install" || mode == "Renew" || mode == "Repair" || mode == "Remove") ? " -ConfirmChanges" : ""),
            WorkingDirectory = payload.Folder, UseShellExecute = false, CreateNoWindow = true,
            RedirectStandardOutput = true, RedirectStandardError = true
        };
        var output = new StringBuilder();
        using (var p = new Process { StartInfo = info }) {
            DataReceivedEventHandler handled = delegate(object s, DataReceivedEventArgs e) { if (e.Data != null) lock(output) { if (output.Length < 150000) output.AppendLine(e.Data); } };
            p.OutputDataReceived += handled; p.ErrorDataReceived += handled;
            p.Start(); p.BeginOutputReadLine(); p.BeginErrorReadLine(); p.WaitForExit();
            return new Result { ExitCode = p.ExitCode, Output = output.ToString() };
        }
    }
    public void TestLayout()
    {
        // Smoke test only; never execute install, repair, renewal or network operations.
        arabic = false; Translate(); CreateControl(); PerformLayout();
        if (buttons.Count != 6 || !buttons["Install"].Text.Contains("Install")) throw new Exception("English form test failed.");
        arabic = true; Translate(); PerformLayout();
        if (!buttons["Install"].Text.Contains("تثبيت") || RightToLeft != RightToLeft.Yes || log.RightToLeft != RightToLeft.No) throw new Exception("Arabic form test failed.");
        if (Run("Status").ExitCode != 0) throw new Exception("Read-only status test failed.");
    }
}

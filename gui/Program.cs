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

[assembly: AssemblyTitle("ZATCA TLS Compatibility Tool")]
[assembly: AssemblyDescription("Independent local TLS compatibility bridge manager")]
[assembly: AssemblyCompany("Ahmed Al-Sanaani")]
[assembly: AssemblyCopyright("Copyright (c) 2026 Ahmed Al-Sanaani")]
[assembly: System.Runtime.Versioning.TargetFramework(".NETFramework,Version=v4.5.1")]
[assembly: AssemblyProduct("ZATCA TLS Compatibility Tool")]
[assembly: AssemblyVersion("1.0.3.0")]
[assembly: AssemblyFileVersion("1.0.3.0")]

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
            if (args.Length == 1 && args[0] == "--self-test") {
                string dir=Environment.GetEnvironmentVariable("ZATCA_GUI_PREVIEW_DIR");
                if(Environment.GetEnvironmentVariable("GITHUB_ACTIONS")=="true" && Environment.GetEnvironmentVariable("RUNNER_ENVIRONMENT")=="github-hosted" && !String.IsNullOrEmpty(dir))
                    try{File.WriteAllText(Path.Combine(dir,"layout-test-error.txt"),ex.ToString());}catch{}
                return 1;
            }
            MessageBox.Show(ex.Message, "ZATCA TLS Compatibility Tool", MessageBoxButtons.OK, MessageBoxIcon.Error);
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
    private readonly Label heading, subtitle, credit, status, expiry, warning, diagnosticTitle;
    private readonly LinkLabel footer;
    private const string SupportEmail = "alsnaani@gmail.com";
    private const string ProductVersionText = "1.0.3";
    private readonly Button language, clear, copyDetails, about;
    private readonly RichTextBox log;
    private readonly ProgressBar progress;
    private readonly Panel viewport, canvas, header, statusCard;
    private readonly string[] actions = {"Install", "Verify", "Status", "Repair", "Renew", "Remove"};
    private float scale, nativeScale;
    private bool layingOut;
    private bool selfTesting;
    private bool arabic = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "ar";
    private bool busy;
    private string state = "Unknown", expires = "";
    private readonly Color navy = Color.FromArgb(21, 43, 61), green = Color.FromArgb(0, 115, 102), ink = Color.FromArgb(22, 38, 49), muted = Color.FromArgb(85, 100, 111);

    public Manager(EmbeddedPayload payload)
    {
        this.payload = payload;
        // Explicit device-pixel layout. WinForms will NOT rescale fixed rows a
        // second time on legacy OSes, mixed-DPI displays or when toggling RTL.
        AutoScaleMode = AutoScaleMode.None;
        using (Graphics g = CreateGraphics()) nativeScale = Math.Max(1f, g.DpiX / 96f);
        scale = nativeScale;
        Font = new Font("Tahoma", 12);
        Text = "ZATCA TLS Compatibility Tool";
        StartPosition = FormStartPosition.CenterScreen;
        BackColor = Color.FromArgb(239, 244, 246);
        MinimumSize = new Size(Px(440), Px(340));
        var work = Screen.FromControl(this).WorkingArea;
        ClientSize = new Size(Math.Min(Px(920), Math.Max(Px(400),work.Width-Px(32))), Math.Min(Px(735), Math.Max(Px(295),work.Height-Px(90))));
        viewport = new Panel { Dock=DockStyle.Fill, AutoScroll=true, RightToLeft=RightToLeft.No, BackColor=BackColor };
        canvas = new Panel { BackColor=BackColor, RightToLeft=RightToLeft.No };
        viewport.Controls.Add(canvas); Controls.Add(viewport);
        header = new Panel { BackColor=navy };
        statusCard = new Panel { BackColor=Color.White };
        canvas.Controls.Add(header); canvas.Controls.Add(statusCard);

        heading = LabelOf(19, Color.White, true);
        subtitle = LabelOf(11, Color.FromArgb(225, 238, 242), false);
        credit = LabelOf(10, Color.FromArgb(194, 220, 228), false);
        credit.Text = "Developed by Ahmed Al-Sanaani";
        credit.RightToLeft = RightToLeft.No;
        language = MakeButton(Color.FromArgb(54,81,100), Color.White);
        language.FlatAppearance.BorderSize=0;
        header.Controls.AddRange(new Control[]{heading, subtitle, credit, language});
        language.Click += delegate { arabic = !arabic; Translate(); };

        status=LabelOf(15,ink,true); expiry=LabelOf(11,muted,false);
        statusCard.Controls.AddRange(new Control[]{status,expiry});
        warning=LabelOf(11,ink,false);
        canvas.Controls.Add(warning);

        foreach(string mode in actions) {
            string key=mode;
            Button b=MakeButton(key=="Install" ? green : Color.White, key=="Install" ? Color.White : key=="Remove" ? Color.Maroon : ink);
            b.Click += async delegate { await Perform(key); };
            buttons[key]=b; canvas.Controls.Add(b);
        }

        diagnosticTitle=LabelOf(12,ink,true);
        clear=MakeButton(Color.White,ink);
        copyDetails=MakeButton(Color.White,green);
        log = new RichTextBox { ReadOnly=true, BackColor=Color.White, ForeColor=ink, Font=new Font("Tahoma",11), BorderStyle=BorderStyle.FixedSingle, DetectUrls=false, RightToLeft=RightToLeft.No, WordWrap=true };
        clear.Click += delegate { log.Clear(); UpdateCopyState(); };
        copyDetails.Click += delegate { CopyDiagnosticDetails(); };
        log.TextChanged += delegate { UpdateCopyState(); };
        copyDetails.Enabled=false;
        progress = new ProgressBar { Style=ProgressBarStyle.Marquee, MarqueeAnimationSpeed=0, Visible=false };
        footer=new LinkLabel { Font=new Font("Tahoma",10), LinkColor=green, ActiveLinkColor=navy, VisitedLinkColor=green, AutoSize=false, UseMnemonic=false, RightToLeft=RightToLeft.No, TextAlign=ContentAlignment.MiddleLeft };
        footer.LinkClicked+=delegate { OpenSupportEmail(); };
        about=MakeButton(Color.White,ink);
        about.Click+=delegate { ShowAbout(); };
        canvas.Controls.AddRange(new Control[]{diagnosticTitle,copyDetails,clear,log,progress,footer,about});
        viewport.Resize += delegate { LayoutContent(); };
        Translate();
        Shown += async delegate { if(!selfTesting) await Perform("Status"); };
        FormClosing += delegate(object sender, FormClosingEventArgs e) { if (busy) { e.Cancel = true; MessageBox.Show(this, T("Please wait for the operation to finish.", "يرجى الانتظار حتى تنتهي العملية.")); } };
    }

    private int Px(int units) { return Math.Max(1,(int)Math.Ceiling(units*scale)); }
    private Label LabelOf(float size,Color color,bool bold)
    {
        return new Label { ForeColor=color,Font=new Font("Tahoma",size,bold ? FontStyle.Bold : FontStyle.Regular),TextAlign=ContentAlignment.MiddleLeft,AutoEllipsis=false,AutoSize=false,UseMnemonic=false };
    }
    private Button MakeButton(Color back,Color fore)
    {
        var b=new Button { FlatStyle=FlatStyle.Flat,Font=new Font("Tahoma",11.5f,FontStyle.Bold),BackColor=back,ForeColor=fore,AutoSize=false,UseMnemonic=false,UseVisualStyleBackColor=false };
        b.FlatAppearance.BorderColor=Color.FromArgb(190,205,212);
        return b;
    }
    // TextRenderer and the WinForms label use the same GDI font metrics.
    // Always budget measured wrapped height, plus breathing room for glyphs.
    private int TextHeight(Control c,int width)
    {
        TextFormatFlags flags=TextFormatFlags.WordBreak | TextFormatFlags.NoPrefix | TextFormatFlags.TextBoxControl;
        if(c.RightToLeft==RightToLeft.Yes) flags|=TextFormatFlags.RightToLeft;
        return TextRenderer.MeasureText(c.Text,c.Font,new Size(Math.Max(10,width),10000),flags).Height + Px(8);
    }
    private int ButtonHeight(Button b,int width) { return Math.Max(Px(48),TextHeight(b,width-Px(20))+Px(14)); }
    private void LayoutContent()
    {
        if(layingOut || canvas==null || log==null) return;
        layingOut=true;
        try {
            int m=Px(18), gap=Px(10), pad=Px(16);
            int w=Math.Max(Px(390),viewport.ClientSize.Width-SystemInformation.VerticalScrollBarWidth-2);
            int inner=w-2*m;
            int y=m;
            bool stacked=inner < Px(640);
            int langW=Math.Max(Px(110),TextRenderer.MeasureText(language.Text,language.Font).Width+Px(24));
            int titleW=stacked ? inner-2*pad : inner-3*pad-langW;
            int h1=TextHeight(heading,titleW), h2=TextHeight(subtitle,titleW), h3=TextHeight(credit,titleW);
            int langH=ButtonHeight(language,langW);
            int headerH=stacked ? pad+h1+h2+h3+gap+langH+pad : Math.Max(h1+h2+h3,langH)+2*pad;
            header.SetBounds(m,y,inner,headerH);
            int titleX=stacked || !arabic ? pad : pad+langW+pad;
            heading.SetBounds(titleX,pad,titleW,h1); subtitle.SetBounds(titleX,pad+h1,titleW,h2);
            credit.SetBounds(titleX,pad+h1+h2,titleW,h3);
            language.SetBounds(stacked ? (arabic ? pad : inner-pad-langW) : (arabic ? pad : inner-pad-langW),stacked ? pad+h1+h2+h3+gap : (headerH-langH)/2,langW,langH);
            y+=headerH+gap;
            int statusW=inner-2*pad, statH=TextHeight(status,statusW), expH=TextHeight(expiry,statusW);
            statusCard.SetBounds(m,y,inner,statH+expH+2*pad);
            status.SetBounds(pad,pad,statusW,statH); expiry.SetBounds(pad,pad+statH,statusW,expH);
            y+=statusCard.Height+gap;
            int warnH=TextHeight(warning,inner-Px(12));
            warning.SetBounds(m+Px(6),y,inner-Px(12),warnH); y+=warnH+gap;
            int cols=inner>=Px(690)?3:2;
            if(inner<Px(410)) cols=1;
            int cellW=(inner-(cols-1)*gap)/cols;
            for(int i=0;i<actions.Length;i+=cols) {
                int rowH=Px(48);
                for(int j=0;j<cols && i+j<actions.Length;j++) rowH=Math.Max(rowH,ButtonHeight(buttons[actions[i+j]],cellW));
                for(int j=0;j<cols && i+j<actions.Length;j++) {
                    int col=arabic ? cols-1-j : j;
                    buttons[actions[i+j]].SetBounds(m+col*(cellW+gap),y,cellW,rowH);
                }
                y+=rowH+gap;
            }
            int clearW=Math.Max(Px(98),TextRenderer.MeasureText(clear.Text,clear.Font).Width+Px(20));
            int copyW=Math.Max(Px(138),TextRenderer.MeasureText(copyDetails.Text,copyDetails.Font).Width+Px(20));
            int labelW=inner-clearW-copyW-2*gap;
            if(labelW<Px(140)){
                int labelH=TextHeight(diagnosticTitle,inner);
                diagnosticTitle.SetBounds(m,y,inner,labelH); y+=labelH+gap;
                copyW=(inner-gap)/2; clearW=inner-gap-copyW;
                int h=Math.Max(ButtonHeight(copyDetails,copyW),ButtonHeight(clear,clearW));
                copyDetails.SetBounds(arabic ? m+clearW+gap : m,y,copyW,h);
                clear.SetBounds(arabic ? m : m+copyW+gap,y,clearW,h);
                y+=h+gap;
            }else{
                int headH=Math.Max(TextHeight(diagnosticTitle,labelW),Math.Max(ButtonHeight(clear,clearW),ButtonHeight(copyDetails,copyW)));
                diagnosticTitle.SetBounds(arabic ? m+clearW+copyW+2*gap : m,y,labelW,headH);
                copyDetails.SetBounds(arabic ? m+clearW+gap : m+labelW+gap,y,copyW,headH);
                clear.SetBounds(arabic ? m : m+labelW+copyW+2*gap,y,clearW,headH);
                y+=headH+gap;
            }
            int aboutW=Math.Max(Px(142),TextRenderer.MeasureText(about.Text,about.Font).Width+Px(20));
            int footW=inner-aboutW-gap;
            int footH=Math.Max(TextHeight(footer,footW),ButtonHeight(about,aboutW));
            int logH=Math.Max(Px(152),viewport.ClientSize.Height-y-Px(14)-footH-gap-m);
            log.SetBounds(m,y,inner,logH); y+=logH+gap;
            progress.SetBounds(m,y,inner,Px(8)); y+=Px(11);
            footer.SetBounds(arabic ? m+aboutW+gap : m,y,footW,footH);
            about.SetBounds(arabic ? m : m+footW+gap,y,aboutW,footH);
            y+=footH+m;
            canvas.Size=new Size(w,y);
            viewport.AutoScrollMinSize=canvas.Size;
        } finally { layingOut=false; }
    }
    private string T(string en, string ar) { return arabic ? ar : en; }
    private void Translate()
    {
        // Manually mirror only the content positions, without Win32 RTL layout
        // transformations (these caused clipping in the earlier release).
        RightToLeft = RightToLeft.No;
        RightToLeftLayout = false;
        foreach (var label in new[] {heading, subtitle, status, expiry, warning, diagnosticTitle}) {
            label.RightToLeft = arabic ? RightToLeft.Yes : RightToLeft.No;
            // RTL controls interpret MiddleLeft in reading direction.
            label.TextAlign = ContentAlignment.MiddleLeft;
        }
        foreach(var b in buttons.Values) b.RightToLeft=arabic ? RightToLeft.Yes : RightToLeft.No;
        clear.RightToLeft=copyDetails.RightToLeft=about.RightToLeft=arabic ? RightToLeft.Yes : RightToLeft.No;
        heading.Text = T("ZATCA TLS Compatibility Tool", "أداة توافق الربط مع هيئة الزكاة");
        Text=heading.Text;
        credit.TextAlign=arabic ? ContentAlignment.MiddleRight : ContentAlignment.MiddleLeft;
        subtitle.Text = T("TLS connection compatibility for legacy systems  •  v1.0.3", "معالجة مشكلات اتصال TLS للأنظمة القديمة  •  v1.0.3");
        language.Text = T("العربية", "English");
        buttons["Install"].Text = T("Install bridge", "تثبيت الربط");
        buttons["Verify"].Text = T("Test connection", "فحص الربط");
        buttons["Status"].Text = T("Refresh status", "تحديث الحالة");
        buttons["Repair"].Text = T("Repair / restart", "إصلاح وإعادة التشغيل");
        buttons["Renew"].Text = T("Renew TLS certificate", "تجديد شهادة TLS");
        buttons["Remove"].Text = T("Uninstall bridge", "إزالة الربط");
        warning.Text = T("Local TLS bridge; does not renew CSID. Pause invoice synchronization before changes.", "وسيط TLS محلي، لا يجدد شهادة CSID. أوقف مزامنة الفواتير قبل إجراء التغييرات.");
        diagnosticTitle.Text = T("Operation details", "تفاصيل العملية");
        clear.Text = T("Clear", "مسح");
        copyDetails.Text=T("Copy details", "نسخ الخطأ");
        about.Text = T("About", "حول البرنامج");
        footer.Text="Support: " + SupportEmail;
        footer.RightToLeft=RightToLeft.No;
        footer.TextAlign=arabic?ContentAlignment.MiddleRight:ContentAlignment.MiddleLeft;
        log.RightToLeft = RightToLeft.No;
        UpdateState();
    }
    private void UpdateCopyState()
    {
        copyDetails.Enabled=!String.IsNullOrWhiteSpace(log.Text);
    }
    private string DiagnosticReport(string details)
    {
        return "ZATCA TLS Compatibility Tool — " + ProductVersionText + "\r\n" +
            "Diagnostic report (review and remove sensitive information before sharing)\r\n" +
            "Windows version reported by application: " + Environment.OSVersion.VersionString + "\r\n" +
            "Date: " + DateTimeOffset.Now.ToString("yyyy-MM-dd HH:mm:ss zzz", CultureInfo.InvariantCulture) +
            "\r\n\r\n" + details;
    }
    private void CopyDiagnosticDetails()
    {
        if(String.IsNullOrWhiteSpace(log.Text))return;
        try {
            Clipboard.SetText(DiagnosticReport(log.Text),TextDataFormat.UnicodeText);
            MessageBox.Show(this,T("Details copied. Review and remove any sensitive data, then paste them into an email to "+SupportEmail+". Nothing was sent automatically.",
                "تم نسخ التفاصيل. راجعها واحذف أي بيانات حساسة، ثم الصقها في رسالة إلى "+SupportEmail+". لم يتم إرسال أي بيانات تلقائيًا."),T("Copied","تم النسخ"),MessageBoxButtons.OK,MessageBoxIcon.Information);
        } catch(Exception) {
            log.Focus();log.SelectAll();
            MessageBox.Show(this,T("The clipboard was unavailable. Select or copy the text manually (Ctrl+C).","تعذر الوصول للحافظة. انسخ النص يدويًا باستخدام Ctrl+C."),T("Copy details","نسخ الخطأ"),MessageBoxButtons.OK,MessageBoxIcon.Warning);
        }
    }
    private void OpenSupportEmail()
    {
        try {
            // Open a draft only; never put diagnostics in a URL or transmit them.
            Process.Start("mailto:"+SupportEmail+"?subject="+Uri.EscapeDataString("ZATCA TLS Compatibility Tool - Support"));
        }catch {
            MessageBox.Show(this,T("Send your reviewed diagnostic message to: ","أرسل تفاصيل الخطأ بعد مراجعتها إلى: ")+SupportEmail,T("Technical support","الدعم الفني"),MessageBoxButtons.OK,MessageBoxIcon.Information);
        }
    }
    private void ShowAbout()
    {
        using (var dialog = new Form { Text=T("About this project","حول المشروع"),StartPosition=FormStartPosition.CenterParent,FormBorderStyle=FormBorderStyle.FixedDialog,MaximizeBox=false,MinimizeBox=false,AutoScaleMode=AutoScaleMode.None,Font=Font }) {
            int w=Px(520),m=Px(18), y=m;
            var title=LabelOf(16,ink,true); title.Text=T("ZATCA TLS Compatibility Tool","أداة توافق الربط مع هيئة الزكاة");
            title.RightToLeft=arabic?RightToLeft.Yes:RightToLeft.No;
            var details=LabelOf(12,muted,false);
            details.RightToLeft=arabic?RightToLeft.Yes:RightToLeft.No;
            details.Text=T("Developer: Ahmed Al-Sanaani\r\nVersion: 1.0.3 • MIT • Independent project","المطور: أحمد الصنعاني\r\nالإصدار: 1.0.3 • MIT • مشروع مستقل");
            var email=new LinkLabel { Font=new Font("Tahoma",11),Text=SupportEmail,TextAlign=ContentAlignment.MiddleCenter,RightToLeft=RightToLeft.No };
            email.LinkClicked+=delegate { OpenSupportEmail(); };
            var link=new LinkLabel { Font=new Font("Tahoma",11),Text=T("Project source and support on GitHub","الكود المصدري والدعم على GitHub"),TextAlign=ContentAlignment.MiddleCenter };
            link.LinkClicked+=delegate { try { Process.Start("https://github.com/alsnaani/zatca-legacy-tls-bridge"); } catch(Exception ex) { MessageBox.Show(dialog,ex.Message); } };
            var close=MakeButton(Color.White,ink); close.Text=T("Close","إغلاق"); close.DialogResult=DialogResult.OK;
            foreach(Control c in new Control[]{title,details,email,link,close}) {
                int h=c==close?ButtonHeight(close,w-2*m):TextHeight(c,w-2*m)+Px(10);
                c.SetBounds(m,y,w-2*m,h); dialog.Controls.Add(c); y+=h+Px(8);
            }
            dialog.ClientSize=new Size(w,y+m);
            dialog.AcceptButton=close;
            dialog.ShowDialog(this);
        }
    }
    private void UpdateState()
    {
        string message;
        switch (state) {
            case "Recoverable": message = T("Incomplete setup — recovery available", "تثبيت غير مكتمل — الاستعادة متاحة"); break;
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
        UpdateCopyState();
        foreach (var b in buttons.Values) b.Enabled = !busy;
        buttons["Install"].Enabled = !busy && (state == "Absent" || state == "Recoverable");
        buttons["Install"].Text = state == "Recoverable" ? T("Recover / install", "استعادة وتثبيت") : T("Install bridge", "تثبيت الربط");
        bool installed = state == "Running" || state == "Attention";
        foreach (string mode in new[] {"Verify","Repair","Renew","Remove"}) buttons[mode].Enabled = !busy && installed;
        LayoutContent();
    }
    private bool Confirm(string mode)
    {
        string message;
        switch (mode) {
            case "Install":
                if(state=="Recoverable"){
                    message=T("Preserve the incomplete protected setup in a separate backup folder, then install a new relay? Existing active tasks, listeners or certificate artifacts block recovery. Pause invoice synchronization first. This does not renew CSID.",
                        "هل توافق على حفظ التثبيت غير المكتمل في مجلد احتياطي منفصل ثم تثبيت وسيط جديد؟ وجود مهمة أو منفذ نشط أو ملفات شهادات يمنع الاستعادة. أوقف المزامنة أولاً. لا يتم تجديد CSID.");
                    break;
                }
                message = T("Install the loopback HTTPS relay, trust its locally generated certificate for gw-fatoora.zatca.gov.sa, modify hosts, and create a SYSTEM startup task? Other paths on that hostname will be blocked. Take a backup and pause invoice synchronization first. This does not renew CSID.", "هل توافق على تثبيت وسيط HTTPS محلي، وإضافة شهادة محلية موثوقة للنطاق gw-fatoora.zatca.gov.sa، وتعديل ملف hosts، وإنشاء مهمة تشغيل بصلاحية SYSTEM؟ ستُحظر المسارات الأخرى على هذا النطاق. خذ نسخة احتياطية وأوقف المزامنة أولاً. لا يتم تجديد CSID."); break;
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
            else if (state == "Recoverable" || state == "Conflict") log.AppendText(snapshot.Output + "\r\n");
            if (state == "Conflict") log.AppendText(T("A conflict or unrecognized installation was detected. Existing configuration was not changed.\r\n", "تم اكتشاف تعارض أو تثبيت غير معروف. لم تُعدّل الإعدادات السابقة.\r\n"));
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
        // Test actual text metrics and bounds, not only the presence of controls.
        // Simulate common display-scale factors using equivalent scaled fonts.
        selfTesting=true;
        CreateControl();
        var allLabels=new Label[]{heading,subtitle,credit,status,expiry,warning,diagnosticTitle,footer};
        var allButtons=new List<Button>(buttons.Values){language,clear,copyDetails,about};
        var texts=new List<Control>(allLabels); texts.AddRange(allButtons);
        var originalFonts=new Dictionary<Control,Font>();
        foreach(Control c in texts) originalFonts[c]=c.Font;
        foreach(float factor in new[]{1f,1.25f,1.5f,2f}) {
            scale=factor;
            foreach(Control c in texts) {Font original=originalFonts[c]; c.Font=new Font(original.FontFamily,original.Size*factor/nativeScale,original.Style);}
            foreach(Size size in new[]{new Size(1120,830),new Size(800,600),new Size(640,480)}) {
                ClientSize=size;
                foreach(bool rtl in new[]{false,true}) {
                    arabic=rtl;
                    foreach(string testState in new[]{"Absent","Running","Conflict","Attention","Unknown","Recoverable"}) {
                        state=testState;expires="2027-03-16 18:21";
                        Translate(); LayoutContent();
                        if(state=="Recoverable" && (!buttons["Install"].Enabled || buttons["Remove"].Enabled || buttons["Repair"].Enabled))throw new Exception("Recovery action guard failed.");
                        foreach(Label c in allLabels) {
                            if(c.Width<=0 || c.Height<TextHeight(c,c.Width))throw new Exception("Label text clipped: "+c.Text);
                            if(!c.Parent.ClientRectangle.Contains(c.Bounds))throw new Exception("Label outside parent: "+c.Text);
                        }
                        foreach(Button b in allButtons) {
                            if(b.Width<=0 || b.Height<ButtonHeight(b,b.Width))throw new Exception("Button text clipped: "+b.Text);
                            if(!b.Parent.ClientRectangle.Contains(b.Bounds))throw new Exception("Button outside parent: "+b.Text);
                        }
                        if(log.Height<Px(152) || !canvas.ClientRectangle.Contains(log.Bounds))throw new Exception("Diagnostic pane clipped.");
                        if(arabic && (heading.RightToLeft!=RightToLeft.Yes || log.RightToLeft!=RightToLeft.No))throw new Exception("RTL test failed.");
                        if(credit.Text!="Developed by Ahmed Al-Sanaani" || credit.RightToLeft!=RightToLeft.No)throw new Exception("Developer attribution must remain in English.");
                    }
                }
            }
        }
        // Exercise the report text and enable/disable behavior without accessing
        // a real clipboard or opening an email client in CI.
        // Force creation of the native RichEdit control, even on a hidden test form.
        IntPtr logHandle=log.Handle;
        log.Clear(); UpdateCopyState();
        if(copyDetails.Enabled)throw new Exception("Copy must be disabled for an empty diagnostic pane.");
        log.AppendText("TEST ERROR: synthetic sample only");
        UpdateState();
        if(!copyDetails.Enabled)throw new Exception("Copy did not enable for populated diagnostic pane.");
        if(!DiagnosticReport(log.Text).Contains("TEST ERROR: synthetic sample only"))throw new Exception("Report is missing the diagnostic text.");
        if(!DiagnosticReport(log.Text).Contains(ProductVersionText))throw new Exception("Report is missing the version.");
        if(!footer.Text.Contains(SupportEmail))throw new Exception("Support email is missing.");
        log.Clear(); UpdateCopyState();
        if(copyDetails.Enabled)throw new Exception("Copy remained enabled after clearing details.");
        // Capture clean previews with real WinForms rendering on CI, after
        // resetting all simulated fonts and sizes. No real invoice data.
        scale=nativeScale;foreach(Control c in texts)c.Font=originalFonts[c];
        ClientSize=new Size(Px(920),Px(800));state="Absent";expires="";
        string preview=Environment.GetEnvironmentVariable("ZATCA_GUI_PREVIEW_DIR");
        bool generatePreviews=Environment.GetEnvironmentVariable("GITHUB_ACTIONS")=="true" && Environment.GetEnvironmentVariable("RUNNER_ENVIRONMENT")=="github-hosted" && !String.IsNullOrEmpty(preview);
        if(generatePreviews) { try { Show(); Application.DoEvents(); } catch { generatePreviews=false; } }
        foreach(bool rtl in new[]{false,true}) {
            arabic=rtl;Translate();LayoutContent();
            if(generatePreviews) {
                try {
                    canvas.Refresh();Application.DoEvents();
                    using(var bitmap=new Bitmap(canvas.Width,canvas.Height)){
                        canvas.DrawToBitmap(bitmap,new Rectangle(0,0,canvas.Width,canvas.Height));
                        var colors=new HashSet<int>();
                        for(int x=0;x<bitmap.Width;x+=3)for(int y=0;y<bitmap.Height;y+=3)colors.Add(bitmap.GetPixel(x,y).ToArgb());
                        // Do not publish blank/unrendered previews from a headless runner.
                        if(colors.Count>=25)bitmap.Save(Path.Combine(preview,rtl?"UI-preview-ar.png":"UI-preview-en.png"),System.Drawing.Imaging.ImageFormat.Png);
                    }
                }catch{/* Rendering previews is optional; the real layout assertions above are mandatory. */}
            }
        }
        if(generatePreviews) { try{Hide();}catch{} }
        if(Run("Status").ExitCode!=0) throw new Exception("Read-only status test failed.");
    }
}

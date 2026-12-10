// Shomer for Windows: opens the app window (Edge in app mode, its own profile) and, with --background,
// keeps the browser helper running and shows time left in the notification area.
// Built at install time with the C# compiler that ships with Windows (.NET Framework 4), so it is
// written in C# 5: no string interpolation, no out var.
//
//   Shomer.exe               the window (Start menu)
//   Shomer.exe --background  started at sign-in: tray icon + browser helper

using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Net;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;

static class Shomer
{
    static readonly string Code = AppDomain.CurrentDomain.BaseDirectory;
    static readonly string Data = Env("SHOMER_DATA", Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "Shomer"));
    static readonly int Port = int.Parse(Env("SHOMER_PORT", "47321"));

    static string Env(string name, string fallback)
    {
        string v = Environment.GetEnvironmentVariable(name);
        return string.IsNullOrEmpty(v) ? fallback : v;
    }

    public static string Token()
    {
        try { string t = File.ReadAllText(Path.Combine(Data, "token")).Trim(); return t.Length > 0 ? t : null; }
        catch { return null; }
    }

    [STAThread]
    static void Main(string[] args)
    {
        bool background = args.Length > 0 && args[0] == "--background";
        if (!background) { OpenWindow(); return; }

        bool created;
        using (var only = new Mutex(true, "Local\\ShomerBackground", out created))
        {
            if (!created) return; // already running for this user
            Application.EnableVisualStyles();
            var helper = new Helper();
            helper.Start();
            var tray = new Tray();
            Application.Run();
            helper.Stop();
            tray.Dispose();
        }
    }

    public static void OpenWindow()
    {
        string token = Token();
        if (token == null)
        {
            MessageBox.Show("Shomer's service isn't running yet. Try again in a minute, or run \"shomer doctor\".", "Shomer", MessageBoxButtons.OK, MessageBoxIcon.Information);
            return;
        }
        string url = "http://127.0.0.1:" + Port + "/app/?shell=win&platform=win#t=" + token;
        string edge = FindEdge();
        if (edge == null) { Process.Start(url); return; }
        string profile = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Shomer", "Window");
        var psi = new ProcessStartInfo(edge, "--app=\"" + url + "\" --user-data-dir=\"" + profile + "\" --no-first-run --no-default-browser-check --window-size=1120,760");
        psi.UseShellExecute = false;
        Process.Start(psi);
    }

    static string FindEdge()
    {
        var places = new List<string>();
        foreach (var root in new[] { Environment.GetEnvironmentVariable("ProgramFiles(x86)"), Environment.GetEnvironmentVariable("ProgramFiles"), Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData) })
            if (!string.IsNullOrEmpty(root)) places.Add(Path.Combine(root, "Microsoft", "Edge", "Application", "msedge.exe"));
        foreach (var p in places) if (File.Exists(p)) return p;
        return null;
    }

    public static Dictionary<string, object> State()
    {
        string token = Token();
        if (token == null) return null;
        using (var web = new WebClient())
        {
            web.Headers.Add("Authorization", "Bearer " + token);
            web.Encoding = Encoding.UTF8;
            var json = web.DownloadString("http://127.0.0.1:" + Port + "/api/state");
            var js = new JavaScriptSerializer();
            js.MaxJsonLength = 64 * 1024 * 1024;
            return js.Deserialize<Dictionary<string, object>>(json);
        }
    }
}

// The browser helper (node src\agent\main.js) as a hidden child, restarted if it stops.
class Helper
{
    Process proc;
    volatile bool stopped;

    public void Start()
    {
        if (stopped) return;
        var psi = new ProcessStartInfo(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "node.exe"),
            "\"" + Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "src", "agent", "main.js") + "\"");
        psi.UseShellExecute = false;
        psi.CreateNoWindow = true;
        psi.WorkingDirectory = AppDomain.CurrentDomain.BaseDirectory;
        var p = new Process();
        p.StartInfo = psi;
        p.EnableRaisingEvents = true;
        p.Exited += delegate { ThreadPool.QueueUserWorkItem(delegate { Thread.Sleep(3000); Start(); }); };
        try { p.Start(); proc = p; }
        catch { ThreadPool.QueueUserWorkItem(delegate { Thread.Sleep(10000); Start(); }); }
    }

    public void Stop()
    {
        stopped = true;
        try { if (proc != null && !proc.HasExited) proc.Kill(); } catch { }
    }
}

// Notification-area icon: open the window, see time left.
class Tray : IDisposable
{
    readonly NotifyIcon icon = new NotifyIcon();
    readonly ContextMenuStrip menu = new ContextMenuStrip();
    readonly System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer();
    List<string> rows = new List<string>();

    public Tray()
    {
        icon.Icon = new Icon(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "shomer.ico"), SystemInformation.SmallIconSize);
        icon.Text = "Shomer";
        icon.ContextMenuStrip = menu;
        icon.Visible = true;
        icon.MouseClick += delegate (object s, MouseEventArgs e) { if (e.Button == MouseButtons.Left) Shomer.OpenWindow(); };
        menu.Opening += delegate { Build(); };
        timer.Interval = 30000;
        timer.Tick += delegate { Poll(); };
        timer.Start();
        Poll();
        Build();
    }

    void Build()
    {
        menu.Items.Clear();
        var open = new ToolStripMenuItem("Open Shomer");
        open.Font = new Font(open.Font, FontStyle.Bold);
        open.Click += delegate { Shomer.OpenWindow(); };
        menu.Items.Add(open);
        if (rows.Count > 0)
        {
            menu.Items.Add(new ToolStripSeparator());
            foreach (var r in rows) { var it = new ToolStripMenuItem(r); it.Enabled = false; menu.Items.Add(it); }
        }
    }

    void Poll()
    {
        ThreadPool.QueueUserWorkItem(delegate
        {
            var next = new List<string>();
            try
            {
                var j = Shomer.State();
                var st = j["state"] as Dictionary<string, object>;
                var focus = st["focus"] as Dictionary<string, object>;
                if (focus != null)
                    next.Add("Focus until " + Local(Convert.ToDouble(focus["end"])).ToShortTimeString());
                foreach (var o in (ArrayList)st["limits"])
                {
                    var l = (Dictionary<string, object>)o;
                    if (!(bool)l["applies"]) continue;
                    int left = (int)(Convert.ToDouble(l["leftSec"]) / 60);
                    string stName = (string)l["status"];
                    string v = stName == "off" ? "done for today" : stName == "cooldown" ? "break" : left >= 60 ? (left / 60) + "h " + (left % 60) + "m left" : left + "m left";
                    next.Add(l["name"] + " — " + v);
                    if (next.Count >= 8) break;
                }
            }
            catch { }
            rows = next;
            string tip = rows.Count > 0 ? "Shomer · " + rows[0] : "Shomer";
            icon.Text = tip.Length > 63 ? tip.Substring(0, 63) : tip;
        });
    }

    static DateTime Local(double ms) { return new DateTime(1970, 1, 1, 0, 0, 0, DateTimeKind.Utc).AddMilliseconds(ms).ToLocalTime(); }

    public void Dispose() { icon.Visible = false; icon.Dispose(); timer.Dispose(); }
}

// Owner: Time And Time Studio
// run-tmg.exe — GUI launcher for TMG on Windows (no console window).
// Starts the bundled Node server hidden, opens the TMA window, waits for it
// to close, and stops the server only when this launcher started it.
using System;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

static class TmgLauncher
{
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern int MessageBoxW(IntPtr hWnd, string text, string caption, uint type);

    delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")]
    static extern bool EnumWindows(EnumWindowsProc callback, IntPtr lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern int GetClassName(IntPtr hWnd, StringBuilder name, int maxCount);
    [DllImport("user32.dll")]
    static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint processId);
    [DllImport("user32.dll")]
    static extern bool ShowWindow(IntPtr hWnd, int command);
    [DllImport("user32.dll")]
    static extern bool IsWindowVisible(IntPtr hWnd);

    static readonly string Root = AppDomain.CurrentDomain.BaseDirectory;

    // TMA enables Chromium stderr logging, which calls AllocConsole() when it
    // has no stdout/stderr handles. Hide that console window as soon as it
    // appears so launching from a shortcut shows only the TMA app window.
    static void HideConsoleWindows(int targetPid)
    {
        EnumWindows(delegate(IntPtr hWnd, IntPtr lParam)
        {
            uint pid;
            GetWindowThreadProcessId(hWnd, out pid);
            if ((int)pid != targetPid) return true;
            var name = new StringBuilder(64);
            GetClassName(hWnd, name, name.Capacity);
            if (name.ToString() == "ConsoleWindowClass")
            {
                ShowWindow(hWnd, 0); // SW_HIDE
            }
            return true;
        }, IntPtr.Zero);
    }

    static IntPtr FindMainWindow(int targetPid)
    {
        IntPtr found = IntPtr.Zero;
        EnumWindows(delegate(IntPtr hWnd, IntPtr lParam)
        {
            uint pid;
            GetWindowThreadProcessId(hWnd, out pid);
            if ((int)pid != targetPid) return true;
            var name = new StringBuilder(64);
            GetClassName(hWnd, name, name.Capacity);
            if (name.ToString() == "Chrome_WidgetWin_0" && IsWindowVisible(hWnd))
            {
                found = hWnd;
                return false;
            }
            return true;
        }, IntPtr.Zero);
        return found;
    }

    static void Fail(string message)
    {
        MessageBoxW(IntPtr.Zero, message, "TMG", 0x10);
    }

    static bool Health(int port)
    {
        try
        {
            var request = (HttpWebRequest)WebRequest.Create("http://127.0.0.1:" + port + "/api/health");
            request.Method = "GET";
            request.Timeout = 600;
            request.ReadWriteTimeout = 600;
            request.Proxy = null;
            request.KeepAlive = false;
            using (var response = request.GetResponse() as HttpWebResponse)
            {
                return response != null && (int)response.StatusCode == 200;
            }
        }
        catch
        {
            return false;
        }
    }

    static void KillTree(int pid)
    {
        try
        {
            var psi = new ProcessStartInfo("taskkill.exe", "/PID " + pid + " /T /F");
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.WindowStyle = ProcessWindowStyle.Hidden;
            psi.RedirectStandardOutput = true;
            psi.RedirectStandardError = true;
            using (var proc = Process.Start(psi))
            {
                if (proc != null)
                {
                    proc.WaitForExit(5000);
                }
            }
        }
        catch
        {
        }
    }

    static string FindNode()
    {
        string bundled = Path.Combine(Root, "node.exe");
        if (File.Exists(bundled)) return bundled;
        string path = Environment.GetEnvironmentVariable("PATH") ?? "";
        foreach (string entry in path.Split(';'))
        {
            string dir = entry.Trim();
            if (dir.Length == 0) continue;
            string candidate = Path.Combine(dir, "node.exe");
            if (File.Exists(candidate)) return candidate;
        }
        return null;
    }

    static int Main(string[] args)
    {
        Process serverProcess = null;
        try
        {
            string tma = Path.Combine(Root, "tma.exe");
            string server = Path.Combine(Root, "server", "server.js");
            if (!File.Exists(tma)) { Fail("Shared TMA runtime not found (expected tma.exe beside run-tmg.exe)."); return 1; }
            if (!File.Exists(server)) { Fail("TMG server not found: " + server); return 1; }
            string node = FindNode();
            if (string.IsNullOrEmpty(node)) { Fail("Bundled Node runtime not found (expected node.exe beside run-tmg.exe)."); return 1; }

            int port = 8652;
            string envPort = Environment.GetEnvironmentVariable("TMG_PORT");
            if (!string.IsNullOrEmpty(envPort))
            {
                int parsed;
                if (!int.TryParse(envPort, out parsed) || parsed < 1 || parsed > 65535)
                {
                    Fail("Invalid TMG_PORT: " + envPort);
                    return 1;
                }
                port = parsed;
            }

            int foundPort = 0;
            for (int candidate = port; candidate <= Math.Min(65535, port + 19); candidate++)
            {
                if (Health(candidate)) { foundPort = candidate; break; }
            }

            if (foundPort == 0)
            {
                var lastError = new StringBuilder();
                var psi = new ProcessStartInfo(node, "\"" + server + "\"");
                psi.WorkingDirectory = Root;
                psi.UseShellExecute = false;
                psi.CreateNoWindow = true;
                psi.WindowStyle = ProcessWindowStyle.Hidden;
                psi.RedirectStandardOutput = true;
                psi.RedirectStandardError = true;
                psi.EnvironmentVariables["TMG_PORT"] = port.ToString();
                serverProcess = new Process();
                serverProcess.StartInfo = psi;
                serverProcess.OutputDataReceived += (sender, e) => { };
                serverProcess.ErrorDataReceived += (sender, e) =>
                {
                    if (string.IsNullOrEmpty(e.Data)) return;
                    lock (lastError)
                    {
                        if (lastError.Length < 8192) lastError.AppendLine(e.Data);
                    }
                };
                serverProcess.Start();
                serverProcess.BeginOutputReadLine();
                serverProcess.BeginErrorReadLine();

                DateTime deadline = DateTime.UtcNow.AddSeconds(20);
                while (DateTime.UtcNow < deadline)
                {
                    for (int candidate = port; candidate <= Math.Min(65535, port + 19); candidate++)
                    {
                        if (Health(candidate)) { foundPort = candidate; break; }
                    }
                    if (foundPort != 0) break;
                    if (serverProcess.HasExited) break;
                    Thread.Sleep(150);
                }
                if (foundPort == 0)
                {
                    string details = "";
                    lock (lastError) details = lastError.ToString().Trim();
                    try { if (!serverProcess.HasExited) KillTree(serverProcess.Id); } catch { }
                    Fail("The TMG server did not answer on http://127.0.0.1:" + port + "/" + (details.Length > 0 ? "\n" + details : ""));
                    return 1;
                }
            }

            int exitCode = 0;
            try
            {
                string tmaArgs = "--app-id TMG --size 1280x720 --open-url http://127.0.0.1:" + foundPort + "/";
                string iconFile = Path.Combine(Root, "favicon.ico");
                if (File.Exists(iconFile)) tmaArgs += " --icon \"" + iconFile + "\"";
                var tmaPsi = new ProcessStartInfo(tma, tmaArgs);
                tmaPsi.WorkingDirectory = Root;
                tmaPsi.UseShellExecute = false;
                using (var tmaProcess = Process.Start(tmaPsi))
                {
                    if (tmaProcess == null) { Fail("Could not start the TMG window."); return 1; }
                    int tmaPid = tmaProcess.Id;
                    bool sawMainWindow = false;
                    int goneTicks = 0;
                    while (!tmaProcess.HasExited)
                    {
                        HideConsoleWindows(tmaPid);
                        if (FindMainWindow(tmaPid) != IntPtr.Zero)
                        {
                            sawMainWindow = true;
                            goneTicks = 0;
                        }
                        else if (sawMainWindow)
                        {
                            // TMA's custom frame closes the native window but
                            // can leave the browser process alive; stop the
                            // owned process tree so the server is shut down.
                            goneTicks++;
                            if (goneTicks >= 25) // ~500 ms grace period
                            {
                                try { KillTree(tmaPid); } catch { }
                                tmaProcess.WaitForExit(3000);
                                break;
                            }
                        }
                        Thread.Sleep(20);
                    }
                    if (!tmaProcess.HasExited)
                    {
                        try { KillTree(tmaPid); } catch { }
                        tmaProcess.WaitForExit(3000);
                    }
                    try { exitCode = tmaProcess.HasExited ? tmaProcess.ExitCode : 0; } catch { exitCode = 0; }
                }
            }
            finally
            {
                if (serverProcess != null)
                {
                    try { if (!serverProcess.HasExited) KillTree(serverProcess.Id); } catch { }
                    try { serverProcess.Dispose(); } catch { }
                }
            }
            return exitCode;
        }
        catch (Exception error)
        {
            try { if (serverProcess != null && !serverProcess.HasExited) KillTree(serverProcess.Id); } catch { }
            Fail("TMG failed to start: " + error.Message);
            return 1;
        }
    }
}

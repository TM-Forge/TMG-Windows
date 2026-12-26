// SPDX-License-Identifier: GPL-3.0-or-later
// Owner: Time And Time Studio
// Single-file TMG Windows setup installer. The release zip is embedded as
// payload.zip; running the exe extracts it to the chosen folder and creates
// Desktop + Start Menu shortcuts. Supports /S [/no-shortcuts] for CI tests.
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Threading;
using System.Windows.Forms;

namespace TmgSetup
{
    static class Installer
    {
        public const string AppTitle = "TMG";
        public const string ShortcutDescription = "TMG - Time Mini Game Studio";

        public static string DefaultInstallDir()
        {
            string root = Environment.GetEnvironmentVariable("TMFORGE_ROOT");
            if (String.IsNullOrEmpty(root))
            {
                root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "TM-Forge");
            }
            return Path.Combine(root, "tmg");
        }

        public static void Install(string destination, bool createShortcuts, Action<int, string> report)
        {
            if (String.IsNullOrEmpty(destination)) throw new InvalidOperationException("Install folder is required.");
            destination = Path.GetFullPath(destination.Trim());
            string root = Path.GetPathRoot(destination);
            if (!String.IsNullOrEmpty(root) && String.Equals(destination.TrimEnd('\\'), root.TrimEnd('\\'), StringComparison.OrdinalIgnoreCase))
            {
                throw new InvalidOperationException("Choose a dedicated folder, not a drive root.");
            }
            string work = Path.Combine(Path.GetTempPath(), "tmg-setup-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(work);
            try
            {
                if (report != null) report(5, "Extracting installer payload...");
                string zipPath = Path.Combine(work, "payload.zip");
                using (Stream resource = Assembly.GetExecutingAssembly().GetManifestResourceStream("payload.zip"))
                {
                    if (resource == null) throw new InvalidOperationException("Installer payload is missing.");
                    using (FileStream output = File.Create(zipPath)) resource.CopyTo(output);
                }
                string extracted = Path.Combine(work, "extracted");
                ZipFile.ExtractToDirectory(zipPath, extracted);
                string tmaExe = null;
                foreach (string candidate in Directory.GetFiles(extracted, "tma.exe", SearchOption.AllDirectories))
                {
                    tmaExe = candidate;
                    break;
                }
                if (tmaExe == null) throw new InvalidOperationException("Installer payload does not contain tma.exe.");
                string bundleDir = Path.GetDirectoryName(tmaExe);

                if (report != null) report(35, "Copying TMG files...");
                string parent = Path.GetDirectoryName(destination);
                if (!String.IsNullOrEmpty(parent)) Directory.CreateDirectory(parent);
                string staging = Path.Combine(parent, ".tmg.install." + Guid.NewGuid().ToString("N"));
                try
                {
                    CopyDirectory(bundleDir, staging);
                    if (Directory.Exists(destination)) Directory.Delete(destination, true);
                    Directory.Move(staging, destination);
                }
                catch
                {
                    if (Directory.Exists(staging))
                    {
                        try { Directory.Delete(staging, true); } catch { }
                    }
                    throw;
                }

                if (report != null) report(80, "Creating shortcuts...");
                if (createShortcuts) CreateShortcuts(destination);
                if (report != null) report(100, "Installed to " + destination);
            }
            finally
            {
                try { if (Directory.Exists(work)) Directory.Delete(work, true); } catch { }
            }
        }

        static void CopyDirectory(string source, string destination)
        {
            Directory.CreateDirectory(destination);
            foreach (string dir in Directory.GetDirectories(source))
            {
                string name = Path.GetFileName(dir);
                CopyDirectory(dir, Path.Combine(destination, name));
            }
            foreach (string file in Directory.GetFiles(source))
            {
                string name = Path.GetFileName(file);
                File.Copy(file, Path.Combine(destination, name), true);
            }
        }

        public static void CreateShortcuts(string destination)
        {
            string target = Path.Combine(destination, "run-tmg.bat");
            string icon = Path.Combine(destination, "tma.exe");
            string desktop = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
            if (!String.IsNullOrEmpty(desktop))
            {
                CreateShortcut(Path.Combine(desktop, AppTitle + ".lnk"), target, destination, icon);
            }
            string programs = Environment.GetFolderPath(Environment.SpecialFolder.Programs);
            if (!String.IsNullOrEmpty(programs))
            {
                CreateShortcut(Path.Combine(programs, AppTitle + ".lnk"), target, destination, icon);
            }
        }

        static void CreateShortcut(string linkPath, string targetPath, string workingDirectory, string iconPath)
        {
            Type shellType = Type.GetTypeFromProgID("WScript.Shell");
            if (shellType == null) throw new InvalidOperationException("WScript.Shell is unavailable.");
            dynamic shell = Activator.CreateInstance(shellType);
            dynamic shortcut = shell.CreateShortcut(linkPath);
            shortcut.TargetPath = targetPath;
            shortcut.WorkingDirectory = workingDirectory;
            shortcut.Description = ShortcutDescription;
            if (!String.IsNullOrEmpty(iconPath) && File.Exists(iconPath))
            {
                shortcut.IconLocation = iconPath + ",0";
            }
            shortcut.Save();
        }

        public static bool Launch(string destination)
        {
            string target = Path.Combine(destination, "run-tmg.bat");
            if (!File.Exists(target)) return false;
            try
            {
                ProcessStartInfo info = new ProcessStartInfo();
                info.FileName = target;
                info.WorkingDirectory = destination;
                info.UseShellExecute = true;
                Process.Start(info);
                return true;
            }
            catch
            {
                return false;
            }
        }
    }

    sealed class SetupForm : Form
    {
        readonly TextBox pathBox;
        readonly Button browseButton;
        readonly Button installButton;
        readonly Button closeButton;
        readonly CheckBox launchCheck;
        readonly ProgressBar progress;
        readonly Label statusLabel;
        bool busy;

        public SetupForm()
        {
            Text = "TMG Setup";
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            MinimizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            ClientSize = new Size(540, 270);
            Font = new Font("Segoe UI", 9F);

            Label title = new Label();
            title.Text = "Install TMG (Time Mini Game Studio)";
            title.Font = new Font("Segoe UI", 12F, FontStyle.Bold);
            title.AutoSize = true;
            title.Location = new Point(18, 14);
            Controls.Add(title);

            Label description = new Label();
            description.Text = "Installs TMG for the current user, creates Desktop and Start Menu shortcuts, and can launch it when finished.";
            description.Location = new Point(18, 44);
            description.Size = new Size(504, 36);
            Controls.Add(description);

            Label pathLabel = new Label();
            pathLabel.Text = "Install folder:";
            pathLabel.AutoSize = true;
            pathLabel.Location = new Point(18, 88);
            Controls.Add(pathLabel);

            pathBox = new TextBox();
            pathBox.Location = new Point(18, 108);
            pathBox.Size = new Size(418, 24);
            pathBox.Text = Installer.DefaultInstallDir();
            Controls.Add(pathBox);

            browseButton = new Button();
            browseButton.Text = "Browse...";
            browseButton.Location = new Point(444, 106);
            browseButton.Size = new Size(78, 26);
            browseButton.Click += BrowseClick;
            Controls.Add(browseButton);

            launchCheck = new CheckBox();
            launchCheck.Text = "Launch TMG after install";
            launchCheck.Checked = true;
            launchCheck.AutoSize = true;
            launchCheck.Location = new Point(18, 144);
            Controls.Add(launchCheck);

            progress = new ProgressBar();
            progress.Location = new Point(18, 174);
            progress.Size = new Size(504, 18);
            progress.Minimum = 0;
            progress.Maximum = 100;
            Controls.Add(progress);

            statusLabel = new Label();
            statusLabel.Text = "Ready to install.";
            statusLabel.AutoSize = true;
            statusLabel.Location = new Point(18, 200);
            Controls.Add(statusLabel);

            installButton = new Button();
            installButton.Text = "Install";
            installButton.Location = new Point(364, 228);
            installButton.Size = new Size(78, 26);
            installButton.Click += InstallClick;
            Controls.Add(installButton);

            closeButton = new Button();
            closeButton.Text = "Close";
            closeButton.Location = new Point(448, 228);
            closeButton.Size = new Size(74, 26);
            closeButton.Click += delegate { Close(); };
            Controls.Add(closeButton);

            AcceptButton = installButton;
            CancelButton = closeButton;
            FormClosing += OnFormClosing;
        }

        void BrowseClick(object sender, EventArgs e)
        {
            using (FolderBrowserDialog dialog = new FolderBrowserDialog())
            {
                dialog.Description = "Choose the install folder for TMG";
                string current = pathBox.Text.Trim();
                if (Directory.Exists(current)) dialog.SelectedPath = current;
                else
                {
                    string parent = Path.GetDirectoryName(current);
                    if (!String.IsNullOrEmpty(parent) && Directory.Exists(parent)) dialog.SelectedPath = parent;
                }
                if (dialog.ShowDialog(this) == DialogResult.OK) pathBox.Text = dialog.SelectedPath;
            }
        }

        void SetBusy(bool value)
        {
            busy = value;
            pathBox.Enabled = !value;
            browseButton.Enabled = !value;
            installButton.Enabled = !value;
            launchCheck.Enabled = !value;
            closeButton.Enabled = !value;
        }

        void InstallClick(object sender, EventArgs e)
        {
            if (busy) return;
            string destination;
            try { destination = Path.GetFullPath(pathBox.Text.Trim()); }
            catch (Exception ex)
            {
                MessageBox.Show(this, ex.Message, "TMG Setup", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return;
            }
            if (String.IsNullOrEmpty(pathBox.Text.Trim()))
            {
                MessageBox.Show(this, "Choose an install folder.", "TMG Setup", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return;
            }
            SetBusy(true);
            progress.Value = 0;
            statusLabel.Text = "Installing...";
            bool wantsLaunch = launchCheck.Checked;
            Thread thread = new Thread(delegate()
            {
                try
                {
                    Installer.Install(destination, true, delegate(int percent, string message)
                    {
                        try
                        {
                            BeginInvoke((MethodInvoker)delegate
                            {
                                progress.Value = percent;
                                statusLabel.Text = message;
                            });
                        }
                        catch { }
                    });
                    BeginInvoke((MethodInvoker)delegate
                    {
                        busy = false;
                        closeButton.Enabled = true;
                        pathBox.Enabled = true;
                        browseButton.Enabled = true;
                        installButton.Enabled = true;
                        launchCheck.Enabled = true;
                        installButton.Text = "Install again";
                        statusLabel.Text = "Installed to " + destination;
                        progress.Value = 100;
                        if (wantsLaunch) Installer.Launch(destination);
                    });
                }
                catch (Exception ex)
                {
                    BeginInvoke((MethodInvoker)delegate
                    {
                        SetBusy(false);
                        statusLabel.Text = "Install failed: " + ex.Message;
                        MessageBox.Show(this, ex.Message, "TMG Setup", MessageBoxButtons.OK, MessageBoxIcon.Error);
                    });
                }
            });
            thread.IsBackground = true;
            thread.Start();
        }

        void OnFormClosing(object sender, FormClosingEventArgs e)
        {
            if (busy) e.Cancel = true;
        }
    }

    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            bool silent = false, shortcuts = true;
            foreach (string arg in args)
            {
                string value = arg.ToLowerInvariant();
                if (value == "/s" || value == "/silent" || value == "--silent") silent = true;
                else if (value == "/no-shortcuts" || value == "--no-shortcuts") shortcuts = false;
            }
            if (silent)
            {
                try
                {
                    string destination = Installer.DefaultInstallDir();
                    Installer.Install(destination, shortcuts, null);
                    return 0;
                }
                catch
                {
                    return 1;
                }
            }
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new SetupForm());
            return 0;
        }
    }
}

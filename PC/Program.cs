using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace PC
{
    /// <summary>The window. The menus are the page in ui/; here is what a page cannot do: files, Steam, Discord.</summary>
    internal sealed class Program : Form
    {
        /// <summary>Of the app registered at discord.com/developers. It is public. Empty = the player types one in the settings.</summary>
        private const string DiscordId = "";

        private static readonly string Here = AppDomain.CurrentDomain.BaseDirectory;
        private static readonly string Own = Environment.GetEnvironmentVariable("LAUNCHER_FOLDER") ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "UndertaleDeltaruneLauncher");
        private static readonly string Art = Path.Combine(Own, "art"), Look = Path.Combine(Here, "look"), SettingsFile = Path.Combine(Own, "settings.json"), Backups = Path.Combine(Own, "Backups");

        private readonly WebView2 view = new WebView2 { Dock = DockStyle.Fill, DefaultBackgroundColor = Color.Black };
        private readonly JavaScriptSerializer json = new JavaScriptSerializer { MaxJsonLength = 50000000 };
        private readonly System.Windows.Forms.Timer watch = new System.Windows.Forms.Timer { Interval = 2000 };
        private Dictionary<string, object> settings = new Dictionary<string, object>();
        private Discord discord;
        private string lastGames, lastSaves, lastFans, mapped, shownIcon, discordStatus = "off";
        private List<Dictionary<string, object>> wantedArt;
        private bool ready, extracting;
        private int made;
        private Process dojo; // while a fight runs
        private static readonly string DojoProgram = Path.Combine(Here, "dojo.exe"), Mods = Path.Combine(Here, "mods");

        [STAThread]
        private static int Main(string[] arguments)
        {
            if (arguments.Contains("--selftest")) return SelfTest.Run();
            using (var only = new Mutex(true, "UndertaleDeltaruneLauncher", out bool first))
            {
                if (!first) { ShowTheOther(); return 0; }
                Application.EnableVisualStyles();
                // Started from inside the zip, Windows unpacks the program alone
                if (!File.Exists(Path.Combine(Here, "ui", "index.html")) || !File.Exists(Path.Combine(Here, "Microsoft.Web.WebView2.WinForms.dll")))
                {
                    MessageBox.Show("Some of the launcher's files are missing. Unpack the whole zip into a folder and start Launcher.exe there.", "UNDERTALE and DELTARUNE");
                    return 1;
                }
                Application.Run(new Program(arguments.Contains("--photograph")));
                GC.KeepAlive(only);
            }
            return 0;
        }

        [DllImport("user32.dll")] private static extern bool SetForegroundWindow(IntPtr window);
        [DllImport("user32.dll")] private static extern bool ShowWindow(IntPtr window, int how);
        [DllImport("user32.dll")] private static extern bool IsIconic(IntPtr window);

        /// <summary>It is open already: that window comes to the front.</summary>
        private static void ShowTheOther()
        {
            var me = Process.GetCurrentProcess();
            foreach (var other in Process.GetProcessesByName(me.ProcessName))
                if (other.Id != me.Id && other.MainWindowTitle == "UNDERTALE and DELTARUNE")
                {
                    if (IsIconic(other.MainWindowHandle)) ShowWindow(other.MainWindowHandle, 9); // restore
                    SetForegroundWindow(other.MainWindowHandle);
                }
        }

        private Program(bool photograph)
        {
            Text = "UNDERTALE and DELTARUNE";
            BackColor = Color.Black;
            Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            // Sizes are for a screen at 100 %; a sharper one needs more pixels, and a small one has fewer
            float scale;
            using (var screen = Graphics.FromHwnd(IntPtr.Zero)) scale = screen.DpiX / 96;
            var room = Screen.PrimaryScreen.WorkingArea.Size;
            ClientSize = new Size(Math.Min((int) (1100 * scale), room.Width - (int) (20 * scale)), Math.Min((int) (760 * scale), room.Height - (int) (48 * scale)));
            MinimumSize = new Size(Math.Min((int) (760 * scale), room.Width), Math.Min((int) (560 * scale), room.Height));
            StartPosition = FormStartPosition.CenterScreen;
            Controls.Add(view);
            Directory.CreateDirectory(Art);
            try { if (File.Exists(SettingsFile)) settings = json.Deserialize<Dictionary<string, object>>(File.ReadAllText(SettingsFile)) ?? settings; }
            catch (Exception e) when (e is IOException || e is ArgumentException || e is InvalidOperationException) { File.Copy(SettingsFile, SettingsFile + ".broken", true); } // begins anew, keeps the old one
            foreach (var game in Installed.Both)
            {
                game.Find(Setting("folder." + game.Id));
                try { game.Recover(); } catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { }
            }
            FanFight.Load(Path.Combine(Here, "ui", "data", "fights.json"), id => Setting("fan." + id));
            discord = new Discord(now => { try { BeginInvoke((Action) (() => { discordStatus = now; Post(new Dictionary<string, object> { ["discord"] = now }); })); } catch (InvalidOperationException) { } });
            watch.Tick += (sender, e) => Watch();
            FormClosed += (sender, e) => discord.Dispose(); // a fight goes on without the menus
            Load += async (sender, e) => { if (await Begin() && photograph) await Photograph(); };
            Activated += (sender, e) => { if (ready) view.Focus(); }; // or a controller does nothing until the page is clicked
        }

        private string Setting(string key) => settings.TryGetValue(key, out var value) ? value as string : null;

        // ===[ The page ]===

        private async Task<bool> Begin()
        {
            try
            {
                var options = new CoreWebView2EnvironmentOptions("--autoplay-policy=no-user-gesture-required");
                await view.EnsureCoreWebView2Async(await CoreWebView2Environment.CreateAsync(null, Path.Combine(Own, "browser"), options));
            }
            catch (Exception e) when (e is WebView2RuntimeNotFoundException || e is DllNotFoundException || e is COMException || e is UnauthorizedAccessException)
            {
                if (MessageBox.Show(this, "This needs Microsoft's WebView2, which Windows 11 brings along and Windows 10 usually has too.\n\nOpen Microsoft's page to get it?", Text, MessageBoxButtons.YesNo) == DialogResult.Yes)
                    Process.Start(new ProcessStartInfo("https://developer.microsoft.com/microsoft-edge/webview2/") { UseShellExecute = true });
                Close();
                return false;
            }
            var core = view.CoreWebView2;
            core.Settings.AreDevToolsEnabled = core.Settings.AreDefaultContextMenusEnabled = core.Settings.IsStatusBarEnabled = core.Settings.IsZoomControlEnabled = core.Settings.AreBrowserAcceleratorKeysEnabled = false;
            core.SetVirtualHostNameToFolderMapping("app.local", Path.Combine(Here, "ui"), CoreWebView2HostResourceAccessKind.Allow);
            core.SetVirtualHostNameToFolderMapping("art.local", Art, CoreWebView2HostResourceAccessKind.Allow);
            if (Directory.Exists(Look)) core.SetVirtualHostNameToFolderMapping("look.local", Look, CoreWebView2HostResourceAccessKind.Allow);
            MapGames();
            // Nothing but its own page
            core.NavigationStarting += (sender, e) => e.Cancel = !e.Uri.StartsWith("https://app.local/", StringComparison.Ordinal);
            core.NewWindowRequested += (sender, e) => e.Handled = true;
            core.PermissionRequested += (sender, e) => e.State = CoreWebView2PermissionState.Deny;
            core.WebMessageReceived += (sender, e) => { if (e.Source.StartsWith("https://app.local/", StringComparison.Ordinal)) Asked(json.Deserialize<Dictionary<string, object>>(e.WebMessageAsJson)); };
            core.ProcessFailed += (sender, e) =>
            {
                if (e.ProcessFailedKind == CoreWebView2ProcessFailedKind.RenderProcessExited) core.Reload();
                else if (e.ProcessFailedKind == CoreWebView2ProcessFailedKind.BrowserProcessExited) BeginInvoke((Action) (() => { MessageBox.Show(this, "The page of the menus has stopped. Start the launcher again.", Text); Close(); }));
            };
            core.Navigate("https://app.local/index.html");
            return true;
        }

        /// <summary>The songs are played from the games' own folders.</summary>
        private void MapGames()
        {
            var now = Installed.Undertale.Folder + "|" + Installed.Deltarune.Folder;
            if (now == mapped) return;
            mapped = now;
            if (Installed.Undertale.Folder != null) view.CoreWebView2.SetVirtualHostNameToFolderMapping("ut.local", Installed.Undertale.Folder, CoreWebView2HostResourceAccessKind.Allow);
            if (Installed.Deltarune.Folder != null) view.CoreWebView2.SetVirtualHostNameToFolderMapping("dr.local", Installed.Deltarune.Folder, CoreWebView2HostResourceAccessKind.Allow);
        }

        private void Post(object news) { if (ready && !IsDisposed && view.CoreWebView2 != null) view.CoreWebView2.PostWebMessageAsJson(json.Serialize(news)); }
        private void Toast(string text) => Post(new Dictionary<string, object> { ["toast"] = text });

        private void Asked(Dictionary<string, object> message)
        {
            string Word(string key) => message.TryGetValue(key, out var value) ? value as string : null;
            var game = Installed.Both.FirstOrDefault(one => one.Id == Word("game"));
            Carefully(() =>
            {
                switch (Word("command"))
                {
                    case "ready":
                        ready = true;
                        lastGames = lastSaves = lastFans = null;
                        Post(new Dictionary<string, object> { ["version"] = Assembly.GetExecutingAssembly().GetName().Version.ToString(2), ["settings"] = settings, ["have"] = Have(), ["discord"] = discordStatus, ["builtInId"] = DiscordId != "",
                            ["can"] = new[] { "restore", "fans", File.Exists(DojoProgram) ? "dojo" : "", File.Exists(Path.Combine(Mods, "mewmew.pck")) ? "mewmew" : "", File.Exists(Path.Combine(Mods, "mewmew_skin.png")) ? "mewPicture" : "" }, ["dojo"] = new Dictionary<string, object> { ["running"] = dojo != null }, ["fans"] = Fans(), ["times"] = Times(),
                            ["look"] = Directory.Exists(Look) ? Directory.GetFiles(Look, "game_*").Select(Path.GetFileName).ToArray() : new string[0], ["games"] = Games(), ["saves"] = Saves() });
                        watch.Start();
                        break;
                    case "set":
                        settings[Word("key")] = message["value"];
                        Keep();
                        break;
                    case "play": game?.Play(); break;
                    case "dojo": Fight(message); break;
                    case "playFan": FanFight.With(Word("id"))?.Play(); break;
                    case "chooseFan": if (FanFight.With(Word("id")) is FanFight fight) BeginInvoke((Action) (() => Carefully(() => Choose(fight)))); break;
                    // A dialog waits until the page's message has been dealt with: WebView2 does not like one inside
                    case "choose": if (game != null) BeginInvoke((Action) (() => Carefully(() => Choose(game)))); break;
                    case "restore": if (game != null) BeginInvoke((Action) (() => Carefully(() => Restore(game)))); break;
                    case "backup": if (game != null) Toast("Saved as " + game.BackUp(Backups)); break;
                    case "show":
                        var folder = Word("what") == "backups" ? Backups : Installed.Both.FirstOrDefault(one => one.Id == Word("what"))?.SavesFolder;
                        if (folder == Backups) Directory.CreateDirectory(folder);
                        if (folder != null && Directory.Exists(folder)) Process.Start("explorer.exe", "\"" + folder + "\""); else Toast("There is no such folder yet.");
                        break;
                    case "extract": Extract((IEnumerable) message["jobs"]); break;
                    case "presence":
                        var on = !(settings.TryGetValue("discord", out var wanted) && wanted is bool yes && !yes);
                        discord.Show(on ? DiscordId != "" ? DiscordId : Setting("discordId") ?? "" : null, Word("details"), Word("state"), Convert.ToInt64(message["start"]));
                        break;
                    case "icon": WindowIcon(Word("id")); break;
                }
            });
        }

        private void Carefully(Action what)
        {
            try { what(); }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException || e is System.ComponentModel.Win32Exception || e is InvalidDataException || e is ArgumentException) { Toast("That did not work: " + e.Message); }
        }

        private void Restore(Installed game)
        {
            if (game.IsRunning) { Toast(game.Process + " is running. Close it first."); return; }
            Directory.CreateDirectory(Backups);
            using (var dialog = new OpenFileDialog { Title = "A backup of " + game.Process, Filter = "Zip files|*.zip", InitialDirectory = Backups })
            {
                if (dialog.ShowDialog(this) != DialogResult.OK) return;
                var found = game.ReadBackup(dialog.FileName);
                var question = "Restore " + Path.GetFileName(dialog.FileName) + "?\n\nIts saves replace the ones " + game.Process + " has now. Those are backed up first.\n\n" +
                    "Steam Cloud may bring its own copy back when you start the game. If Steam asks, keep the files on this PC. To be sure, switch Steam Cloud off for the game first (in Steam: the game's Properties).";
                if (MessageBox.Show(this, question, Text, MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
                var kept = game.Restore(found, Backups);
                Post(new Dictionary<string, object> { ["restored"] = true });
                Toast(kept == null ? "Restored." : "Restored. The saves from before are in " + kept);
                Watch();
            }
        }

        private void Keep()
        {
            File.WriteAllText(SettingsFile + ".new", json.Serialize(settings));
            if (File.Exists(SettingsFile)) File.Replace(SettingsFile + ".new", SettingsFile, null); else File.Move(SettingsFile + ".new", SettingsFile);
        }

        // ===[ The games ]===

        private static Dictionary<string, object> Games() => Installed.Both.ToDictionary(game => game.Id, game => (object) new Dictionary<string, object> {
            ["folder"] = game.Folder, ["running"] = game.IsRunning, ["chapters"] = game == Installed.Deltarune ? game.Chapters : new int[0] });

        private static Dictionary<string, object> Saves() => Installed.Both.ToDictionary(game => game.Id, game => (object) game.Saves());

        /// <summary>When each save was written, for the one to show first.</summary>
        private static Dictionary<string, object> Times() => Installed.Both.ToDictionary(game => game.Id, game => (object) (Directory.Exists(game.SavesFolder) ? new DirectoryInfo(game.SavesFolder).GetFiles() : new FileInfo[0])
            .GroupBy(file => file.Name.ToLowerInvariant()).ToDictionary(files => files.Key, files => (object) new DateTimeOffset(files.First().LastWriteTimeUtc).ToUnixTimeMilliseconds()));

        private static Dictionary<string, object> Fans() => FanFight.All.ToDictionary(fight => fight.Id, fight => (object) new Dictionary<string, object> { ["folder"] = fight.Folder, ["running"] = fight.IsRunning });

        /// <summary>Every two seconds: is a game running, did it save?</summary>
        private void Watch()
        {
            try { LookAround(); } catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { } // a folder went away: the next look
        }

        private void LookAround()
        {
            var games = Games();
            var text = json.Serialize(games);
            if (text != lastGames) { lastGames = text; Post(new Dictionary<string, object> { ["games"] = games }); }
            var stamp = string.Join("|", Installed.Both.SelectMany(game => Directory.Exists(game.SavesFolder) ? new DirectoryInfo(game.SavesFolder).GetFiles().Select(file => file.Name + file.LastWriteTimeUtc.Ticks) : new string[0]));
            if (stamp != lastSaves) { lastSaves = stamp; Post(new Dictionary<string, object> { ["saves"] = Saves(), ["times"] = Times() }); }
            var fans = Fans();
            var fansText = json.Serialize(fans);
            if (fansText != lastFans) { lastFans = fansText; Post(new Dictionary<string, object> { ["fans"] = fans }); }
        }

        private void Choose(Installed game)
        {
            using (var dialog = new FolderBrowserDialog { Description = "The folder of " + game.Process + ", with data.win in it", ShowNewFolderButton = false, SelectedPath = game.Folder ?? "" })
            {
                if (dialog.ShowDialog(this) != DialogResult.OK) return;
                if (!Installed.LooksRight(dialog.SelectedPath, game)) { Toast("That does not look like " + game.Process + ": there is no fitting data.win in it."); return; }
                game.Find(dialog.SelectedPath);
                settings["folder." + game.Id] = dialog.SelectedPath;
                Keep();
                MapGames();
                Post(new Dictionary<string, object> { ["settings"] = settings });
                Watch();
            }
        }

        /// <summary>Our own engine fights in its own window. It reads the game's folder; what the game saves goes to one that is thrown away.</summary>
        private void Fight(Dictionary<string, object> job)
        {
            var game = Installed.Both.FirstOrDefault(one => one.Id == job["game"] as string);
            if (dojo != null || game?.Folder == null) return;
            string folder = Path.Combine(Own, "dojo"), jobFile = Path.Combine(folder, "job.txt"), result = Path.Combine(folder, "result.json"), scratch = Path.Combine(folder, "scratch");
            Directory.CreateDirectory(scratch);
            File.Delete(result);
            var font = Path.Combine(Look, "game_main.ttf");
            string Number(string key) => job.TryGetValue(key, out var value) ? value is bool yes ? yes ? "1" : "0" : Convert.ToInt32(value).ToString() : "0";
            string List(string key) => job.TryGetValue(key, out var value) && value is IEnumerable all && !(value is string) ? string.Join(",", all.Cast<object>().Select(one => Convert.ToString(one, System.Globalization.CultureInfo.InvariantCulture))) : "";
            File.WriteAllLines(jobFile, new[] {
                "data=" + Path.Combine(game.Folder, "data.win").Replace('\\', '/'), "scratch=" + scratch.Replace('\\', '/'), "mods=" + Mods.Replace('\\', '/'), "title=Battle Dojo", "deltarune=" + (game == Installed.Deltarune ? 1 : 0),
                "font=" + (File.Exists(font) ? font : Path.Combine(Here, "ui", "data", "PixelType.ttf")), "fontName=" + (File.Exists(font) ? "GameMain" : "Pixel Type"), "battles=" + List("battles"), "best=" + List("best")
            }.Concat(new[] { "level", "heal", "practice", "slow", "fast", "hits", "noItems", "soul", "mewSkin", "calm", "splits", "music", "effects" }.Select(key => key + "=" + Number(key))), new System.Text.UTF8Encoding(false));
            dojo = new Process { StartInfo = new ProcessStartInfo(DojoProgram, "run \"" + jobFile + "\" \"" + result + "\"") { UseShellExecute = false, CreateNoWindow = true }, EnableRaisingEvents = true, SynchronizingObject = this };
            dojo.Exited += (sender, e) =>
            {
                dojo?.Dispose();
                dojo = null;
                Post(new Dictionary<string, object> { ["dojo"] = new Dictionary<string, object> { ["running"] = false } });
                Carefully(() => Post(new Dictionary<string, object> { ["dojoResult"] = File.Exists(result) ? json.Deserialize<Dictionary<string, object>>(File.ReadAllText(result)) : new Dictionary<string, object> { ["error"] = "The fight stopped unexpectedly." } }));
                Activate();
            };
            try { dojo.Start(); } catch { dojo = null; throw; }
            Post(new Dictionary<string, object> { ["dojo"] = new Dictionary<string, object> { ["running"] = true } });
        }

        private void Choose(FanFight fight)
        {
            using (var dialog = new FolderBrowserDialog { Description = "The folder of " + fight.Name + ", with data.win in it", ShowNewFolderButton = false, SelectedPath = fight.Folder ?? "" })
            {
                if (dialog.ShowDialog(this) != DialogResult.OK) return;
                if (!fight.Find(dialog.SelectedPath)) { Toast("That is not " + fight.Name + ": it needs the folder with its data.win and its program."); return; }
                settings["fan." + fight.Id] = fight.Folder;
                Keep();
                Post(new Dictionary<string, object> { ["settings"] = settings });
                Watch();
            }
        }

        // ===[ Pictures and sounds, once for each version of the games ]===

        private static string[] Have() => Directory.GetFiles(Art).Select(Path.GetFileNameWithoutExtension).ToArray();

        private async void Extract(IEnumerable jobs)
        {
            wantedArt = jobs.Cast<Dictionary<string, object>>().ToList(); // another folder was chosen meanwhile: that comes next
            if (extracting) return;
            extracting = true;
            try
            {
                while (wantedArt != null)
                {
                    var work = wantedArt;
                    wantedArt = null;
                    await Task.Run(() => { foreach (var job in work) Extract(Convert.ToInt32(job["chapter"]), job); });
                }
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException || e is System.ComponentModel.Win32Exception) { Toast("The pictures could not be made: " + e.Message); }
            finally { extracting = false; }
            Post(new Dictionary<string, object> { ["have"] = Have(), ["made"] = ++made });
        }

        private static void Extract(int chapter, Dictionary<string, object> job)
        {
            var data = Installed.Data(chapter);
            if (data == null) return;
            foreach (var kind in new[] { "icons", "sounds" })
            {
                var list = job[kind] as string;
                if (string.IsNullOrEmpty(list)) continue;
                string done = Path.Combine(Own, "made-" + chapter + "-" + kind + ".txt"), mark = "1 " + new FileInfo(data).Length + "\n" + list, names = Path.Combine(Own, "list.txt");
                if (File.Exists(done) && File.ReadAllText(done) == mark) continue;
                File.WriteAllText(names, list);
                using (var tool = Process.Start(new ProcessStartInfo(Path.Combine(Here, "art.exe"), kind + " \"" + names + "\" \"" + data + "\" \"" + Art + "\"") { UseShellExecute = false, CreateNoWindow = true }))
                    if (!tool.WaitForExit(120000)) { tool.Kill(); continue; }
                File.WriteAllText(done, mark); // also when some are missing: not at every start
            }
        }

        private void WindowIcon(string id)
        {
            if (id == shownIcon) return; // asked for at every page, and each new one keeps a handle
            shownIcon = null;
            var path = string.IsNullOrEmpty(id) || id.Any(letter => !char.IsLetterOrDigit(letter) && letter != '_') ? null : Path.Combine(Art, id + ".png");
            if (path == null || !File.Exists(path)) { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); return; }
            using (var picture = new Bitmap(path))
            using (var large = new Bitmap(64, 64))
            {
                using (var draw = Graphics.FromImage(large))
                {
                    draw.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.NearestNeighbor;
                    draw.PixelOffsetMode = System.Drawing.Drawing2D.PixelOffsetMode.Half;
                    draw.DrawImage(picture, 0, 0, 64, 64);
                }
                Icon = Icon.FromHandle(large.GetHicon());
                shownIcon = id; // shortcut: a handle stays for each change of the icon, a few in a lifetime
            }
        }

        // ===[ For the test on a build server ]===

        private async Task Photograph()
        {
            await Task.Delay(9000);
            foreach (var page in new[] { "chooser", "home", "awards", "garden", "saves", "settings", "fans", "dojo" })
            {
                await view.CoreWebView2.ExecuteScriptAsync((page == "home" ? "game = 'undertale'; " : "") + "open('" + page + "')");
                await Task.Delay(2500);
                using (var file = File.Create(Path.Combine(Own, page + ".png"))) await view.CoreWebView2.CapturePreviewAsync(CoreWebView2CapturePreviewImageFormat.Png, file);
            }
            Close();
        }
    }
}

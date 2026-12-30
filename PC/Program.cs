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

        private static readonly string Own = Start.Own, Ui = Path.Combine(Start.Parts, "ui");
        private static readonly string Art = Path.Combine(Own, "art"), SettingsFile = Path.Combine(Own, "settings.json"), Backups = Path.Combine(Own, "Backups");

        private readonly WebView2 view = new WebView2 { Dock = DockStyle.Fill, DefaultBackgroundColor = Color.Black };
        private readonly JavaScriptSerializer json = new JavaScriptSerializer { MaxJsonLength = 50000000 };
        private readonly System.Windows.Forms.Timer watch = new System.Windows.Forms.Timer { Interval = 2000 };
        private Dictionary<string, object> settings = new Dictionary<string, object>();
        private Discord discord;
        private string lastGames, lastSaves, lastFans, mapped, shownIcon, discordStatus = "off";
        private List<Dictionary<string, object>> wantedArt;
        private readonly Stage stage = new Stage { Dock = DockStyle.Fill, BackColor = Color.Black, Visible = false };
        private Rectangle small; // where the window was before it filled the screen, for a fight
        private bool ready, extracting;
        private int made;
        private Process dojo; // while a fight runs
        private bool adding;
        private string later; // said once the page is there again

        public static int Run(string[] arguments)
        {
            if (arguments.Contains("--selftest")) return SelfTest.Run();
            using (var only = new Mutex(true, "UndertaleDeltaruneLauncher", out bool first))
            {
                if (!first) { ShowTheOther(); return 0; }
                Application.EnableVisualStyles();
                Application.Run(new Program(arguments));
                GC.KeepAlive(only);
            }
            return 0;
        }

        [DllImport("user32.dll")] private static extern bool SetForegroundWindow(IntPtr window);
        [DllImport("user32.dll")] private static extern bool ShowWindow(IntPtr window, int how);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string kind, string title); // for the test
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

        private Program(string[] arguments)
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
            Controls.Add(stage);
            stage.FillScreen += () => FillScreen(FormBorderStyle != FormBorderStyle.None);
            foreach (var folder in new[] { Art, Extras.Look, Extras.Mods }) Directory.CreateDirectory(folder);
            try { if (File.Exists(SettingsFile)) settings = json.Deserialize<Dictionary<string, object>>(File.ReadAllText(SettingsFile)) ?? settings; }
            catch (Exception e) when (e is IOException || e is ArgumentException || e is InvalidOperationException) { File.Copy(SettingsFile, SettingsFile + ".broken", true); } // begins anew, keeps the old one
            foreach (var game in Installed.Both)
            {
                game.Find(Setting("folder." + game.Id));
                try { game.Recover(); } catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { }
            }
            FanFight.Load(Path.Combine(Ui, "data", "fights.json"), id => Setting("fan." + id));
            discord = new Discord(now => { try { BeginInvoke((Action) (() => { discordStatus = now; Post(new Dictionary<string, object> { ["discord"] = now }); })); } catch (InvalidOperationException) { } });
            watch.Tick += (sender, e) => Watch();
            FormClosed += (sender, e) => discord.Dispose(); // a fight notices that its window is gone, and ends
            Load += async (sender, e) =>
            {
                await Carried();
                if (!await Begin()) return;
                if (arguments.Contains("--photograph")) await Photograph();
                else Add(arguments.Where(File.Exists)); // dropped on the program itself
            };
            Activated += (sender, e) => { if (ready && dojo == null) view.Focus(); }; // or a controller does nothing until the page is clicked
        }

        private string Setting(string key) => settings.TryGetValue(key, out var value) ? value as string : null;

        // ===[ The page ]===

        private async Task<bool> Begin()
        {
            try
            {
                CoreWebView2Environment.SetLoaderDllFolderPath(Start.Parts);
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
            core.SetVirtualHostNameToFolderMapping("app.local", Ui, CoreWebView2HostResourceAccessKind.Allow);
            core.SetVirtualHostNameToFolderMapping("art.local", Art, CoreWebView2HostResourceAccessKind.Allow);
            core.SetVirtualHostNameToFolderMapping("look.local", Extras.Look, CoreWebView2HostResourceAccessKind.Allow);
            MapGames();
            // Nothing but its own page
            core.NavigationStarting += (sender, e) => e.Cancel = !e.Uri.StartsWith("https://app.local/", StringComparison.Ordinal);
            core.ContainsFullScreenElementChanged += (sender, e) => FillScreen(core.ContainsFullScreenElement); // F4 in a fight that is a page
            core.NewWindowRequested += (sender, e) => e.Handled = true;
            core.PermissionRequested += (sender, e) => e.State = CoreWebView2PermissionState.Deny;
            core.WebMessageReceived += (sender, e) => { if (e.Source.StartsWith("https://app.local/", StringComparison.Ordinal))
            {
                var message = json.Deserialize<Dictionary<string, object>>(e.WebMessageAsJson);
                if (message.TryGetValue("command", out var command) && command as string == "add" && e.AdditionalObjects?.Count > 0) Add(e.AdditionalObjects.OfType<CoreWebView2File>().Select(file => file.Path).ToArray());
                else Asked(message);
            } };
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
        private void Toast(string text) { if (ready) Post(new Dictionary<string, object> { ["toast"] = text }); else later = later == null ? text : later + "\n" + text; }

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
                        foreach (var page in FanFight.All.Where(one => one.IsPage)) page.IsRunning = false; // it went with the page
                        lastGames = lastSaves = lastFans = null;
                        Post(new Dictionary<string, object> { ["version"] = Assembly.GetExecutingAssembly().GetName().Version.ToString(2), ["settings"] = settings, ["have"] = Have(), ["discord"] = discordStatus, ["builtInId"] = DiscordId != "",
                            ["can"] = Can(), ["dojo"] = new Dictionary<string, object> { ["running"] = dojo != null }, ["fans"] = Fans(), ["times"] = Times(),
                            ["look"] = Directory.GetFiles(Extras.Look, "game_*").Select(Path.GetFileName).ToArray(), ["games"] = Games(), ["saves"] = Saves() });
                        watch.Start();
                        if (later != null) Toast(later);
                        later = null;
                        break;
                    case "add": BeginInvoke((Action) (() => Pick("Something for the launcher", null))); break;
                    case "set":
                        settings[Word("key")] = message["value"];
                        Keep();
                        break;
                    case "play": game?.Play(); break;
                    case "dojo": Fight(message); break;
                    case "playFan": PlayFan(FanFight.With(Word("id"))); break;
                    case "fanEnded":
                        foreach (var page in FanFight.All.Where(one => one.IsPage)) page.IsRunning = false;
                        FillScreen(false);
                        Post(new Dictionary<string, object> { ["fans"] = Fans() });
                        if (Word("error") is string wrong && wrong != "") Toast(wrong);
                        break;
                    case "chooseFan": if (FanFight.With(Word("id")) is FanFight fight) BeginInvoke((Action) (() => Pick(fight.Name, chosen => { if (!fight.Find(chosen)) return false; settings["fan." + fight.Id] = chosen; return true; }))); break;
                    // A dialog waits until the page's message has been dealt with: WebView2 does not like one inside
                    case "choose": if (game != null) BeginInvoke((Action) (() => Pick(game.Process, chosen => { if (!Installed.LooksRight(chosen, game)) return false; game.Find(chosen); settings["folder." + game.Id] = chosen; return true; }))); break;
                    case "restore": if (game != null) BeginInvoke((Action) (() => Carefully(() => Restore(game)))); break;
                    case "backup": if (game != null) Toast("Saved as " + game.BackUp(Backups)); break;
                    case "show":
                        var folder = Word("what") == "backups" ? Backups : Word("what") == "licences" ? Path.Combine(Start.Parts, "licences") : Installed.Both.FirstOrDefault(one => one.Id == Word("what"))?.SavesFolder;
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
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException || e is System.ComponentModel.Win32Exception || e is InvalidDataException || e is ArgumentException || e is NotSupportedException) { Toast("That did not work: " + e.Message); }
        }

        private void Restore(Installed game)
        {
            if (game.IsRunning) { Toast(game.Process + " is running. Close it first."); return; }
            Directory.CreateDirectory(Backups);
            using (var dialog = new OpenFileDialog { Title = "A backup of " + game.Process, Filter = "Zip files|*.zip", InitialDirectory = Backups })
            {
                if (dialog.ShowDialog(this) == DialogResult.OK) Restore(game, dialog.FileName);
            }
        }

        private void Restore(Installed game, string file)
        {
            if (game.IsRunning) { Toast(game.Process + " is running. Close it first."); return; }
            var found = game.ReadBackup(file);
            var question = "Restore " + Path.GetFileName(file) + "?\n\nIts saves replace the ones " + game.Process + " has now. Those are backed up first.\n\n" +
                "Steam Cloud may bring its own copy back when you start the game. If Steam asks, keep the files on this PC. To be sure, switch Steam Cloud off for the game first (in Steam: the game's Properties).";
            if (MessageBox.Show(this, question, Text, MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
            var kept = game.Restore(found, Backups);
            Post(new Dictionary<string, object> { ["restored"] = true });
            Toast(kept == null ? "Restored." : "Restored. The saves from before are in " + kept);
            Watch();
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

        private static string[] Can() => new[] { "restore", "fans", "dojo", "add", File.Exists(Path.Combine(Extras.Mods, "mewmew.pck")) ? "mewmew" : "", File.Exists(Path.Combine(Extras.Mods, "mewmew_skin.png")) ? "mewPicture" : "" };

        // ===[ Adding things ]===

        /// <summary>A zip, or the data.win of a folder that is unpacked already, which `use` takes.</summary>
        private void Pick(string what, Func<string, bool> use)
        {
            using (var dialog = new OpenFileDialog { Title = what + ": a zip" + (use != null ? ", or its data.win" : ""), Filter = use != null ? "Zip or data.win|*.zip;data.win" : "Zip|*.zip|Mad Mew Mew (MMMP.exe)|MMMP.exe;*.pck", Multiselect = use == null })
            {
                if (dialog.ShowDialog(this) != DialogResult.OK) return;
                if (use == null || !Path.GetFileName(dialog.FileName).Equals("data.win", StringComparison.OrdinalIgnoreCase)) { Add(dialog.FileNames); return; }
                Carefully(() =>
                {
                    if (!use(Path.GetDirectoryName(dialog.FileName))) { Toast("That is not " + what + "."); return; }
                    Keep();
                    PostAll();
                });
            }
        }

        private static bool IsMewMew(string path)
        {
            using (var tool = Process.Start(Start.AsEngine("mewmew", path))) return tool.WaitForExit(60000) && tool.ExitCode == 0;
        }

        private async void Add(IEnumerable<string> paths)
        {
            if (adding) { Toast("One at a time: the last one is still being added."); return; }
            adding = true;
            try
            {
                foreach (var path in paths.ToArray())
                {
                    Post(new Dictionary<string, object> { ["busy"] = "Adding " + Path.GetFileName(path) });
                    Extras.Result result = null;
                    string wrong = null;
                    try { result = await Task.Run(() => Extras.Add(path, IsMewMew)); }
                    catch (Exception e) when (e is IOException || e is UnauthorizedAccessException || e is InvalidDataException || e is ArgumentException || e is NotSupportedException || e is System.ComponentModel.Win32Exception) { wrong = e.Message; }
                    Post(new Dictionary<string, object> { ["busy"] = "" });
                    if (wrong != null) { Toast(wrong); continue; }
                    if (result.Saves != null) { Carefully(() => Restore(result.Saves, path)); continue; }
                    foreach (var fight in result.Fights) settings["fan." + fight.Id] = fight.Folder;
                    foreach (var game in result.Games) settings["folder." + game.Id] = game.Folder;
                    Carefully(Keep);
                    var said = string.Join(" ", new[] { result.Added.Count > 0 ? "Added " + string.Join(" and ", result.Added) + "." : null }.Concat(result.Notes).Where(text => text != null));
                    if (result.Added.Contains("the art of the menus")) { ready = false; watch.Stop(); view.CoreWebView2.Reload(); } else PostAll(); // the page reads its fonts once
                    Toast(said);
                }
            }
            finally { adding = false; }
        }

        private void PostAll()
        {
            MapGames();
            Post(new Dictionary<string, object> { ["settings"] = settings, ["can"] = Can(), ["fans"] = Fans(), ["games"] = Games() });
        }

        /// <summary>A copy of this program can carry a zip at its end (append.py). It is added once.</summary>
        private async Task Carried()
        {
            var me = Application.ExecutablePath;
            await Task.Run(() => Carefully(() => Extras.TakeOver(Path.GetDirectoryName(me))));
            var mark = new FileInfo(me).Length.ToString();
            if (Setting("carried") == mark) return;
            try { await Task.Run(() => Extras.Add(me, IsMewMew)); }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException || e is InvalidDataException) { } // it carries none, as most do
            settings["carried"] = mark;
            Carefully(Keep);
        }

        /// <summary>Our own engine fights in its own window. It reads the game's folder; what the game saves goes to one that is thrown away.</summary>
        private void Fight(Dictionary<string, object> job)
        {
            var game = Installed.Both.FirstOrDefault(one => one.Id == job["game"] as string);
            if (dojo != null || game?.Folder == null) return;
            string folder = Path.Combine(Own, "dojo"), jobFile = Path.Combine(folder, "job.txt"), result = Path.Combine(folder, "result.json"), scratch = Path.Combine(folder, "scratch");
            Directory.CreateDirectory(scratch);
            File.Delete(result);
            var font = Path.Combine(Extras.Look, "game_main.ttf");
            string Number(string key) => job.TryGetValue(key, out var value) ? value is bool yes ? yes ? "1" : "0" : Convert.ToInt32(value).ToString() : "0";
            string List(string key) => job.TryGetValue(key, out var value) && value is IEnumerable all && !(value is string) ? string.Join(",", all.Cast<object>().Select(one => Convert.ToString(one, System.Globalization.CultureInfo.InvariantCulture))) : "";
            File.WriteAllLines(jobFile, new[] {
                "data=" + Path.Combine(game.Folder, "data.win").Replace('\\', '/'), "scratch=" + scratch.Replace('\\', '/'), "mods=" + Extras.Mods.Replace('\\', '/'), "deltarune=" + (game == Installed.Deltarune ? 1 : 0),
                "font=" + (File.Exists(font) ? font : Path.Combine(Ui, "data", "PixelType.ttf")), "fontName=" + (File.Exists(font) ? "GameMain" : "Pixel Type"), "battles=" + List("battles"), "best=" + List("best"),
                "window=" + stage.Handle.ToInt64() // it draws in here
            }.Concat(new[] { "level", "heal", "practice", "slow", "fast", "hits", "noItems", "soul", "mewSkin", "calm", "splits", "music", "effects" }.Select(key => key + "=" + Number(key))), new System.Text.UTF8Encoding(false));
            Host(jobFile, result, new Dictionary<string, object> { ["dojo"] = new Dictionary<string, object> { ["running"] = true } }, how =>
            {
                Post(new Dictionary<string, object> { ["dojo"] = new Dictionary<string, object> { ["running"] = false } });
                Post(new Dictionary<string, object> { ["dojoResult"] = how });
            });
        }

        /// <summary>The same engine runs the whole game of a fan fight, with saves of its own that stay.</summary>
        private void PlayFan(FanFight fight)
        {
            if (dojo != null || fight == null) return;
            if (!fight.Find(fight.Folder)) throw new IOException(fight.Name + " is not in its folder any more. Choose it again in Settings.");
            if (fight.IsPage) // in a frame over the menus; the page tells when it ends
            {
                if (FanFight.All.Any(one => one.IsRunning)) return;
                view.CoreWebView2.SetVirtualHostNameToFolderMapping("fight.local", fight.Folder, CoreWebView2HostResourceAccessKind.Allow);
                fight.IsRunning = true;
                Post(new Dictionary<string, object> { ["fans"] = Fans(), ["fightPage"] = "https://fight.local/index.html" });
                return;
            }
            string folder = Path.Combine(Own, "dojo"), jobFile = Path.Combine(folder, "job.txt"), result = Path.Combine(folder, "result.json"), font = Path.Combine(Extras.Look, "game_main.ttf");
            Directory.CreateDirectory(folder);
            File.Delete(result);
            int Percent(string key, int otherwise) => settings.TryGetValue(key, out var value) && value != null ? Convert.ToInt32(value) : otherwise;
            File.WriteAllLines(jobFile, new[] {
                "fan=1", "data=" + Path.Combine(fight.Folder, "data.win").Replace('\\', '/'), "scratch=" + fight.Saves().Replace('\\', '/'), "window=" + stage.Handle.ToInt64(), "music=" + Percent("musicVolume", 60), "effects=" + Percent("effectsVolume", 80),
                "font=" + (File.Exists(font) ? font : Path.Combine(Ui, "data", "PixelType.ttf")), "fontName=" + (File.Exists(font) ? "GameMain" : "Pixel Type")
            }, new System.Text.UTF8Encoding(false));
            fight.IsRunning = true;
            try
            {
                Host(jobFile, result, new Dictionary<string, object> { ["fans"] = Fans() }, how =>
                {
                    fight.IsRunning = false;
                    Post(new Dictionary<string, object> { ["fans"] = Fans() });
                    if (how.TryGetValue("error", out var error) && error as string is string text && text != "") Toast(text);
                });
            }
            catch { fight.IsRunning = false; throw; }
        }

        /// <summary>Runs the engine in this window, and brings the menus back after it.</summary>
        private void Host(string jobFile, string result, Dictionary<string, object> begins, Action<Dictionary<string, object>> ended)
        {
            dojo = new Process { StartInfo = Start.AsEngine("dojo", "run", jobFile, result), EnableRaisingEvents = true, SynchronizingObject = this };
            dojo.Exited += (sender, e) =>
            {
                dojo?.Dispose();
                dojo = null;
                if (IsDisposed) return;
                FillScreen(false);
                view.Visible = true;
                stage.Visible = false;
                view.Focus();
                var how = new Dictionary<string, object> { ["error"] = "The fight stopped unexpectedly." };
                Carefully(() => { if (File.Exists(result)) how = json.Deserialize<Dictionary<string, object>>(File.ReadAllText(result)); });
                ended(how);
            };
            try { dojo.Start(); } catch { dojo = null; throw; }
            stage.Visible = true;
            view.Visible = false;
            Post(begins);
        }

        /// <summary>F4 in a fight.</summary>
        private void FillScreen(bool on)
        {
            if (on == (FormBorderStyle == FormBorderStyle.None)) return;
            if (on)
            {
                small = WindowState == FormWindowState.Normal ? Bounds : Rectangle.Empty; // empty = it was maximised
                WindowState = FormWindowState.Normal;
                FormBorderStyle = FormBorderStyle.None;
                Bounds = Screen.FromControl(this).Bounds;
                return;
            }
            FormBorderStyle = FormBorderStyle.Sizable;
            if (small.IsEmpty) WindowState = FormWindowState.Maximized; else Bounds = small;
        }

        /// <summary>The part of the window that a fight draws in. The engine posts a message to it for F4.</summary>
        private sealed class Stage : Panel
        {
            public event Action FillScreen;
            protected override void WndProc(ref Message m)
            {
                if (m.Msg == 0x8001) FillScreen?.Invoke(); else base.WndProc(ref m); // WM_APP + 1: main.c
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
                using (var tool = Process.Start(Start.AsEngine(kind, names, data, Art)))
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
            await view.CoreWebView2.ExecuteScriptAsync("tell('playFan', { id: 'cats' })"); // the stand-in of tools/cats
            await Task.Delay(9000);
            using (var file = File.Create(Path.Combine(Own, "cats.png"))) await view.CoreWebView2.CapturePreviewAsync(CoreWebView2CapturePreviewImageFormat.Png, file);
            await view.CoreWebView2.ExecuteScriptAsync("endFight('')");
            await Task.Delay(1000);
            // A fight in this window. The server has no game, so it ends with an error; the menus must be back after it
            await view.CoreWebView2.ExecuteScriptAsync("game = 'undertale'; toBattle({ battles: [1] })");
            var seen = "";
            for (int i = 0; i < 100; i++)
            {
                await Task.Delay(50);
                var now = (dojo != null ? "fight" : "none") + (stage.Visible ? " shown" : " hidden") + (stage.Visible && FindWindowEx(stage.Handle, IntPtr.Zero, "Dojo", null) != IntPtr.Zero ? " inside" : "") + (view.Visible ? " menus" : "");
                if (!seen.EndsWith(now + "\n")) seen += now + "\n";
            }
            File.WriteAllText(Path.Combine(Own, "fight.txt"), seen);
            Close();
        }
    }
}

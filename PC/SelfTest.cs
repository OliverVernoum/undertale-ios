using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.IO.Pipes;
using System.Linq;
using System.Text;
using System.Threading;

namespace PC
{
    /// <summary>Launcher.exe --selftest: with made-up folders and a stand-in for Discord. 0 = fine, the rest is in selftest.txt.</summary>
    internal static class SelfTest
    {
        private static void Same(object a, object b) { if (!Equals(a, b)) throw new Exception(a + " instead of " + b); }

        public static int Run()
        {
            var said = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "selftest.txt");
            try { Steam(); Fans(); Zips(); Restoring(); DiscordFrames(); File.WriteAllText(said, "fine"); return 0; }
            catch (Exception e) { File.WriteAllText(said, e.ToString()); return 1; }
        }

        private static void Steam()
        {
            var steam = Path.Combine(Path.GetTempPath(), "steam " + Guid.NewGuid()); var other = steam + " \u00e9";
            foreach (var folder in new[] { steam + "\\steamapps", other + "\\steamapps\\common\\Undertale", other + "\\steamapps\\common\\DELTARUNE\\chapter1_windows" }) Directory.CreateDirectory(folder);
            File.WriteAllText(steam + "\\steamapps\\libraryfolders.vdf", "\"libraryfolders\"\n{\n\t\"0\"\n\t{\n\t\t\"path\"\t\t\"" + steam.Replace("\\", "\\\\") + "\"\n\t}\n\t\"1\"\n\t{\n\t\t\"path\"\t\t\"" + other.Replace("\\", "\\\\") + "\"\n\t}\n}");
            File.WriteAllText(other + "\\steamapps\\appmanifest_391540.acf", "\"AppState\"\n{\n\t\"appid\"\t\"391540\"\n\t\"installdir\"\t\t\"Undertale\"\n}");
            File.WriteAllText(other + "\\steamapps\\appmanifest_1671210.acf", "\"installdir\"\t\t\"..\\\\..\"");
            File.WriteAllText(other + "\\steamapps\\common\\Undertale\\data.win", "FORM");
            File.WriteAllText(other + "\\steamapps\\common\\DELTARUNE\\data.win", "FORM");
            Same(string.Join("|", Installed.Libraries(steam)), steam + "|" + other);
            var found = Installed.InLibrary(other, 391540);
            Same(found, other + "\\steamapps\\common\\Undertale");
            Same(Installed.InLibrary(steam, 391540), null);
            Same(Installed.InLibrary(other, 1671210), null); // a name may not lead out of the folder
            Same(Installed.LooksRight(found, Installed.Undertale), true);
            Same(Installed.LooksRight(found, Installed.Deltarune), false);
            Same(Installed.LooksRight(other + "\\steamapps\\common\\DELTARUNE", Installed.Deltarune), true);
            Directory.Delete(steam, true);
            Directory.Delete(other, true);
        }

        private static void Fans()
        {
            var folder = Path.Combine(Path.GetTempPath(), "fan " + Guid.NewGuid());
            Directory.CreateDirectory(folder);
            void Data(string name)
            {
                using (var file = new BinaryWriter(File.Create(folder + "\\data.win")))
                {
                    file.Write(Encoding.ASCII.GetBytes("FORM")); file.Write(0); file.Write(Encoding.ASCII.GetBytes("GEN8")); file.Write(0);
                    file.Write(new byte[40]); file.Write(80); file.Write(new byte[16]); file.Write(name.Length); file.Write(Encoding.ASCII.GetBytes(name)); file.Write((byte) 0);
                }
            }
            FanFight.Load(Path.Combine(Start.Parts, "ui", "data", "fights.json"), id => null);
            var fight = FanFight.With("disbelief");
            Same(fight.Find(folder), false); // empty
            Data(fight.InternalName);
            Same(FanFight.NameIn(folder + "\\data.win"), fight.InternalName);
            Same(FanFight.With("scampton").Find(folder), false);
            Same(fight.Find(folder), true);
            Directory.Delete(folder, true);
        }

        /// <summary>LAUNCHER_FOLDER must be an empty folder for the test.</summary>
        private static void Zips()
        {
            string own = Start.Own, zip = Path.Combine(own, "in.zip"), outside = Path.Combine(own, "evil.txt");
            byte[] Data(string name)
            {
                var made = new MemoryStream();
                using (var file = new BinaryWriter(made)) { file.Write(Encoding.ASCII.GetBytes("FORM")); file.Write(0); file.Write(Encoding.ASCII.GetBytes("GEN8")); file.Write(0); file.Write(new byte[40]); file.Write(80); file.Write(new byte[16]); file.Write(name.Length); file.Write(Encoding.ASCII.GetBytes(name)); file.Write((byte) 0); }
                return made.ToArray();
            }
            Extras.Result Add(byte[] data, params string[] names)
            {
                File.Delete(zip);
                using (var to = ZipFile.Open(zip, ZipArchiveMode.Create))
                    foreach (var name in names) using (var entry = to.CreateEntry(name).Open()) { var bytes = name.EndsWith("data.win") ? data : Encoding.ASCII.GetBytes("new"); entry.Write(bytes, 0, bytes.Length); }
                return Extras.Add(zip, path => File.ReadAllText(path) == "new");
            }
            void Refused(byte[] data, params string[] names)
            {
                try { Add(data, names); } catch (IOException) { Same(Directory.Exists(Path.Combine(own, "unpacking")), false); return; }
                throw new Exception("taken: " + string.Join(" ", names));
            }
            var fight = FanFight.With("disbelief");
            var songs = Enumerable.Range(0, 25).Select(n => "UT/mus_" + n + ".ogg").ToArray();
            Refused(Data("SOMETHING"), "a/data.win", "a/x.exe");
            Refused(Data("UNDERTALE"), "a/data.win", "a/x.exe"); // a mod
            Refused(Data(fight.InternalName), "a/data.win", "a/x.exe", "a/../../evil.txt");
            Refused(Data(fight.InternalName), "a/data.win", "a/x.exe", "a//evil.txt");
            Same(File.Exists(outside), false);
            fight.Folder = null;
            Same(string.Join(",", Add(Data(fight.InternalName), "a/b/data.win", "a/b/x.exe", "a/b/sub/song.ogg", "a/b/unins000.exe", "a/readme.txt").Added), fight.Name);
            Same(fight.Folder, Path.Combine(Extras.Fights, "disbelief"));
            Same(File.Exists(Path.Combine(fight.Folder, "sub", "song.ogg")), true);
            Same(File.Exists(Path.Combine(fight.Folder, "x.exe")), false); // no program is taken
            Add(Data(fight.InternalName), "data.win", "y.ogg"); // again: only the new one stays
            Same(Directory.GetFiles(fight.Folder, "*", SearchOption.AllDirectories).Length, 2);
            var cats = FanFight.With("cats");
            Refused(null, "c/fight.txt", "c/index.pck"); // of some other fight: its fight.txt does not say cats
            cats.Folder = null;
            var pages = Path.Combine(folder, "pages.zip");
            using (var to = ZipFile.Open(pages, ZipArchiveMode.Create))
                foreach (var name in new[] { "c/fight.txt", "c/index.html", "c/index.pck", "c/evil.dll" }) using (var entry = new StreamWriter(to.CreateEntry(name).Open())) entry.Write("cats\n");
            Same(string.Join(",", Extras.Add(pages, path => false).Added), cats.Name);
            Same(cats.Folder, Path.Combine(Extras.Fights, "cats"));
            Same(Directory.GetFiles(cats.Folder).Length, 3);
            foreach (var game in Installed.Both) game.Folder = null;
            Same(string.Join(",", Add(Data("UNDERTALE"), songs.Concat(new[] { "UT/data.win", "UT/UNDERTALE.exe" }).ToArray()).Added), "UNDERTALE");
            Same(Installed.Undertale.Folder, Path.Combine(Extras.Games, "undertale"));
            Same(Add(Data("UNDERTALE"), songs.Concat(new[] { "UT/data.win" }).ToArray()).Notes.Count, 1); // here already
            Same(string.Join(",", Add(Data("DELTARUNE"), "D/chapter1_windows/data.win", "D/data.win", "D/DELTARUNE.exe").Added), "DELTARUNE");
            Same(File.Exists(Path.Combine(Extras.Games, "deltarune", "chapter1_windows", "data.win")), true);
            Same(string.Join(",", Add(null, "x/MMMP.exe", "x/mewmew_skin.png", "look/game_main.ttf", "look/other.png").Added), "Mad Mew Mew,the art of the menus");
            Same(File.ReadAllText(Path.Combine(Extras.Mods, "mewmew.pck")), "new");
            Same(Directory.GetFiles(Extras.Look).Length, 1);
            Same(Add(null, "undertale.ini", "file0").Saves, Installed.Undertale);
            Refused(null, "holiday.jpg");
            File.WriteAllText(zip, "no zip");
            try { Extras.Add(zip, path => true); throw new Exception("taken: no zip"); } catch (IOException) { }
            // From beside the program, never over newer ones
            var beside = Path.Combine(own, "beside");
            foreach (var name in new[] { "look/game_main.ttf", "look/game_title.ttf", "look/other.png", "mods/mewmew.pck" }) { var file = Path.Combine(beside, name); Directory.CreateDirectory(Path.GetDirectoryName(file)); File.WriteAllText(file, "old"); }
            Extras.TakeOver(beside);
            Same(File.ReadAllText(Path.Combine(Extras.Look, "game_main.ttf")) + File.ReadAllText(Path.Combine(Extras.Look, "game_title.ttf")) + File.ReadAllText(Path.Combine(Extras.Mods, "mewmew.pck")), "newoldnew");
            Same(Directory.GetFiles(Extras.Look).Length, 2);
        }

        private static void Restoring()
        {
            var root = Path.Combine(Path.GetTempPath(), "restore " + Guid.NewGuid());
            string saves = Path.Combine(root, "UNDERTALE"), backups = Path.Combine(root, "Backups"), zip = Path.Combine(root, "in.zip");
            var game = Installed.Undertale;
            var real = game.SavesFolder;
            game.SavesFolder = saves;
            try
            {
                Directory.CreateDirectory(saves + "\\sub");
                File.WriteAllText(saves + "\\file0", "old");
                File.WriteAllText(saves + "\\file9", "gone after");
                File.WriteAllText(saves + "\\notes.txt", "mine");
                File.WriteAllText(saves + "\\sub\\x", "kept");
                void Zip(params string[] names)
                {
                    File.Delete(zip);
                    using (var to = ZipFile.Open(zip, ZipArchiveMode.Create))
                        foreach (var name in names) using (var writer = new StreamWriter(to.CreateEntry(name).Open())) writer.Write("new");
                }
                void Refused(params string[] names)
                {
                    Zip(names);
                    try { game.ReadBackup(zip); } catch (IOException) { return; }
                    throw new Exception("taken: " + string.Join(" ", names));
                }
                Refused("filech1_0", "dr.ini"); // the other game's
                Refused("config.ini", "evil.exe");
                Refused("file0", "folder/File0");
                Zip("Folder/File0", "../undertale.ini", "evil.exe");
                var found = game.ReadBackup(zip);
                Same(string.Join(" ", found.Keys.OrderBy(name => name)), "file0 undertale.ini");
                var kept = game.Restore(found, backups);
                Same(File.ReadAllText(saves + "\\file0"), "new");
                Same(File.Exists(saves + "\\file9"), false);
                Same(File.ReadAllText(saves + "\\notes.txt"), "mine");
                Same(File.ReadAllText(saves + "\\sub\\x"), "kept");
                Same(Directory.GetDirectories(root).Length, 2); // saves and backups, nothing left beside them
                Same(game.ReadBackup(Path.Combine(backups, kept))["file9"].Length, "gone after".Length);
                game.BackUp(backups); game.BackUp(backups); // twice in one second
                Same(Directory.GetFiles(backups, "*.zip").Length, 3);
                Directory.Move(saves, saves + ".launcher-old"); // stopped between the two moves
                game.Recover();
                Same(File.ReadAllText(saves + "\\file0"), "new");
            }
            finally
            {
                game.SavesFolder = real;
                if (Directory.Exists(root)) Directory.Delete(root, true);
            }
        }

        private static void DiscordFrames()
        {
            var name = "launcher-test-" + Guid.NewGuid() + "-";
            var statuses = new List<string>();
            using (var server = new NamedPipeServerStream(name + "0", PipeDirection.InOut, 1, PipeTransmissionMode.Byte, PipeOptions.Asynchronous))
            using (var discord = new Discord(now => { lock (statuses) statuses.Add(now); }, name))
            {
                Same(Discord.IsId("123"), false);
                discord.Show("123456789012345678", "DELTARUNE", "Chapter 5, Garden, LV 1", 1700000000);
                if (!server.WaitForConnectionAsync().Wait(20000)) throw new Exception("nobody came");
                Same(Discord.Read(server, out var body), 0);
                Same(Encoding.UTF8.GetString(body), "{\"v\":1,\"client_id\":\"123456789012345678\"}");
                Discord.Write(server, 1, new Dictionary<string, object> { ["evt"] = "READY" });
                Same(Discord.Read(server, out body), 1);
                var text = Encoding.UTF8.GetString(body);
                foreach (var part in new[] { "\"SET_ACTIVITY\"", "\"details\":\"DELTARUNE\"", "\"state\":\"Chapter 5, Garden, LV 1\"", "\"start\":1700000000", "\"pid\":" + Process.GetCurrentProcess().Id }) if (!text.Contains(part)) throw new Exception(part + " is not in " + text);
                Discord.Write(server, 3, "ping"); // answered with the same
                Same(Discord.Read(server, out body), 4);
                Discord.Write(server, 1, new Dictionary<string, object>());
                discord.Show(null, "", "", 0); // switched off: Discord is told to show nothing
                Same(Discord.Read(server, out body), 1);
                if (!Encoding.UTF8.GetString(body).Contains("\"activity\":null")) throw new Exception("still shown");
                Discord.Write(server, 1, new Dictionary<string, object>());
                for (int i = 0; i < 100; i++) { lock (statuses) if (statuses.LastOrDefault() == "off") break; Thread.Sleep(100); }
                lock (statuses) Same(string.Join(" ", statuses.Skip(statuses.IndexOf("on"))), "on off");
            }
        }
    }
}

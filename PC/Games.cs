using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Win32;

namespace PC
{
    /// <summary>One of the two games as Steam has installed it. Its folder is only read.</summary>
    internal sealed class Installed
    {
        public readonly string Id, Process;
        public readonly int SteamId;
        public string SavesFolder; // settable for the test
        public string Folder; // null = not found

        private Installed(string id, int steamId, string process) { Id = id; SteamId = steamId; Process = process; SavesFolder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), process); }

        public static readonly Installed Undertale = new Installed("undertale", 391540, "UNDERTALE"), Deltarune = new Installed("deltarune", 1671210, "DELTARUNE");
        public static readonly Installed[] Both = { Undertale, Deltarune };

        public bool IsRunning
        {
            get
            {
                var found = System.Diagnostics.Process.GetProcessesByName(Process);
                foreach (var one in found) one.Dispose();
                return found.Length > 0;
            }
        }

        /// <summary>The data.win of UNDERTALE, or of a chapter of DELTARUNE.</summary>
        public static string Data(int chapter)
        {
            var game = chapter == 0 ? Undertale : Deltarune;
            if (game.Folder == null) return null;
            var path = chapter == 0 ? Path.Combine(game.Folder, "data.win") : Path.Combine(game.Folder, "chapter" + chapter + "_windows", "data.win");
            return File.Exists(path) ? path : null;
        }

        public int[] Chapters => Enumerable.Range(1, 9).Where(chapter => Data(chapter) != null).ToArray();

        public static bool LooksRight(string folder, Installed game) =>
            !string.IsNullOrEmpty(folder) && File.Exists(Path.Combine(folder, "data.win")) && (game == Undertale) == !Directory.Exists(Path.Combine(folder, "chapter1_windows"));

        private string Unpacked => Path.Combine(Extras.Games, Id);

        /// <summary>`chosen` by the player, or else where Steam says it is, or else out of a zip.</summary>
        public void Find(string chosen)
        {
            Folder = LooksRight(chosen, this) ? chosen : Libraries(SteamFolder()).Select(library => InLibrary(library, SteamId)).FirstOrDefault(folder => LooksRight(folder, this)) ?? (LooksRight(Unpacked, this) ? Unpacked : null);
        }

        private static string SteamFolder()
        {
            var path = Registry.GetValue(@"HKEY_CURRENT_USER\Software\Valve\Steam", "SteamPath", null) as string
                ?? Registry.GetValue(@"HKEY_LOCAL_MACHINE\SOFTWARE\WOW6432Node\Valve\Steam", "InstallPath", null) as string;
            return path?.Replace('/', '\\');
        }

        // ===[ Steam's own lists, which are text: "key"  "value" ]===

        private static IEnumerable<string> Values(string file, string key)
        {
            string text;
            try { text = File.ReadAllText(file); } catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { yield break; }
            foreach (Match match in Regex.Matches(text, "\"" + key + "\"\\s+\"((?:[^\"\\\\]|\\\\.)*)\"", RegexOptions.IgnoreCase)) yield return match.Groups[1].Value.Replace("\\\\", "\\");
        }

        public static IEnumerable<string> Libraries(string steam)
        {
            if (string.IsNullOrEmpty(steam)) return new string[0];
            return new[] { steam }.Concat(Values(Path.Combine(steam, "steamapps", "libraryfolders.vdf"), "path")).Distinct(StringComparer.OrdinalIgnoreCase);
        }

        public static string InLibrary(string library, int id)
        {
            var name = Values(Path.Combine(library, "steamapps", "appmanifest_" + id + ".acf"), "installdir").FirstOrDefault();
            return string.IsNullOrEmpty(name) || name.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0 ? null : Path.Combine(library, "steamapps", "common", name);
        }

        // ===[ Saves ]===

        private static readonly Regex Known = new Regex(@"^(file\d+|undertale\.ini|system_information_\d+|filech\d+_\d+|dr\.ini)$", RegexOptions.IgnoreCase);

        /// <summary>What the menus read: names and texts.</summary>
        public Dictionary<string, object> Saves()
        {
            var found = new Dictionary<string, object>();
            if (!Directory.Exists(SavesFolder)) return found;
            foreach (var file in new DirectoryInfo(SavesFolder).GetFiles())
            {
                try
                {
                    if (!Known.IsMatch(file.Name) || file.Length > 1000000) continue; // a save is about 20 kB
                    using (var stream = new FileStream(file.FullName, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)) // the game may be writing
                    using (var reader = new StreamReader(stream, Encoding.UTF8)) found[file.Name.ToLowerInvariant()] = reader.ReadToEnd();
                }
                catch (IOException) { }
                catch (UnauthorizedAccessException) { }
            }
            return found;
        }

        /// <summary>A zip with a copy of every save. Returns its name.</summary>
        public string BackUp(string backups)
        {
            var files = Directory.Exists(SavesFolder) ? new DirectoryInfo(SavesFolder).GetFiles() : new FileInfo[0];
            if (files.Length == 0) throw new IOException("There are no saves yet.");
            Directory.CreateDirectory(backups);
            string name = Process + " " + DateTime.Now.ToString("yyyy-MM-dd HH-mm-ss"), path = Path.Combine(backups, name + ".zip");
            for (int n = 2; File.Exists(path); n++) path = Path.Combine(backups, name + " (" + n + ").zip");
            using (var to = new FileStream(path + ".part", FileMode.Create))
            using (var zip = new ZipArchive(to, ZipArchiveMode.Create))
                foreach (var file in files)
                    using (var from = new FileStream(file.FullName, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                    using (var entry = zip.CreateEntry(file.Name).Open()) from.CopyTo(entry);
            File.Move(path + ".part", path);
            return Path.GetFileName(path);
        }

        // ===[ Putting a backup back: Saves.java ]===

        /// <summary>The files that make up the saves; a zip can bring nothing else.</summary>
        private bool IsSave(string name) => Regex.IsMatch(name, this == Undertale ? @"^(file\d+|undertale\.ini|config\.ini|system_information_\d+)\z"
            : @"^(filech\d+_\d+|dr\.ini|true_config\.ini|(keyconfig|config)_\d+\.ini)\z");

        /// <summary>The saves in a zip, without its folders, so nothing can land beside them. Throws if it holds none of this game.</summary>
        public Dictionary<string, byte[]> ReadBackup(string path)
        {
            var found = new Dictionary<string, byte[]>();
            using (var zip = ZipFile.OpenRead(path))
                foreach (var entry in zip.Entries)
                {
                    var name = entry.FullName.Replace('\\', '/').ToLowerInvariant();
                    name = name.Substring(name.LastIndexOf('/') + 1);
                    if (!IsSave(name)) continue;
                    if (found.ContainsKey(name)) throw new IOException("That zip has more than one " + name + ". Nothing was changed.");
                    var bytes = new byte[1 << 20];
                    int length = 0;
                    using (var from = entry.Open())
                        for (int n; length < bytes.Length && (n = from.Read(bytes, length, bytes.Length - length)) > 0;) length += n;
                    if (length == bytes.Length) throw new IOException(name + " is too large for a save. Nothing was changed.");
                    Array.Resize(ref bytes, length);
                    found[name] = bytes;
                }
            // Settings alone do not count: both games have files of those
            if (!found.Keys.Any(name => name.StartsWith("file") || name == (this == Undertale ? "undertale.ini" : "dr.ini") || this == Undertale && name.StartsWith("system_information_")))
                throw new IOException("There are no " + Process + " saves in that zip. Nothing was changed.");
            return found;
        }

        /// <summary>Makes the saves those of `found`: backs up first, builds the new folder beside the old and swaps them. Returns the backup's name, or null.</summary>
        public string Restore(Dictionary<string, byte[]> found, string backups)
        {
            if (IsRunning) throw new IOException(Process + " is running. Close it first. Nothing was changed.");
            Recover();
            string staged = SavesFolder + ".launcher-new", old = SavesFolder + ".launcher-old";
            var before = new DirectoryInfo(SavesFolder);
            if (before.Exists && (before.Attributes & FileAttributes.ReparsePoint) != 0) throw new IOException("The save folder is a link to another place, so it is left alone. Unpack the backup there yourself.");
            var kept = before.Exists && before.GetFiles().Length > 0 ? BackUp(backups) : null;
            if (Directory.Exists(staged)) Directory.Delete(staged, true);
            if (Directory.Exists(old)) Directory.Delete(old, true);
            Directory.CreateDirectory(staged);
            if (before.Exists) Copy(before, staged, file => !IsSave(file.ToLowerInvariant())); // what is no save stays
            foreach (var save in found) File.WriteAllBytes(Path.Combine(staged, save.Key), save.Value);
            if (before.Exists) Directory.Move(SavesFolder, old);
            try { Directory.Move(staged, SavesFolder); }
            catch { Recover(); throw; }
            try { if (Directory.Exists(old)) Directory.Delete(old, true); } catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { } // the next restore tries again
            return kept;
        }

        /// <summary>The PC went off between the two moves: the old saves come back.</summary>
        public void Recover()
        {
            var old = SavesFolder + ".launcher-old";
            if (!Directory.Exists(SavesFolder) && Directory.Exists(old)) Directory.Move(old, SavesFolder);
        }

        private static void Copy(DirectoryInfo from, string to, Func<string, bool> wanted)
        {
            Directory.CreateDirectory(to);
            foreach (var file in from.GetFiles()) if (wanted(file.Name)) file.CopyTo(Path.Combine(to, file.Name));
            foreach (var folder in from.GetDirectories()) Copy(folder, Path.Combine(to, folder.Name), name => true);
        }

        /// <summary>Through Steam, so that its overlay, cloud and hours work as always. A copy out of a zip is started itself.</summary>
        public void Play()
        {
            if (string.Equals(Folder, Unpacked, StringComparison.OrdinalIgnoreCase))
            {
                var program = Path.Combine(Folder, Process + ".exe");
                if (!File.Exists(program)) throw new IOException("There is no " + Process + ".exe in that copy, so only the Battle Dojo can use it.");
                using (System.Diagnostics.Process.Start(new ProcessStartInfo(program) { WorkingDirectory = Folder, UseShellExecute = true })) { }
                return;
            }
            if (SteamFolder() == null) throw new IOException("Steam was not found on this PC, and the games are started through it.");
            System.Diagnostics.Process.Start(new ProcessStartInfo("steam://rungameid/" + SteamId) { UseShellExecute = true });
        }
    }
}

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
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
        private readonly string saves;
        public string Folder; // null = not found

        private Installed(string id, int steamId, string process) { Id = id; SteamId = steamId; Process = process; saves = process; }

        public static readonly Installed Undertale = new Installed("undertale", 391540, "UNDERTALE"), Deltarune = new Installed("deltarune", 1671210, "DELTARUNE");
        public static readonly Installed[] Both = { Undertale, Deltarune };

        public string SavesFolder => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), saves);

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

        /// <summary>`chosen` by the player, or else where Steam says it is.</summary>
        public void Find(string chosen)
        {
            Folder = LooksRight(chosen, this) ? chosen : Libraries(SteamFolder()).Select(library => InLibrary(library, SteamId)).FirstOrDefault(folder => LooksRight(folder, this));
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
                if (!Known.IsMatch(file.Name) || file.Length > 1000000) continue; // a save is about 20 kB
                try
                {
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
            var path = Path.Combine(backups, Process + " " + DateTime.Now.ToString("yyyy-MM-dd HH-mm-ss") + ".zip");
            using (var to = new FileStream(path + ".part", FileMode.Create))
            using (var zip = new System.IO.Compression.ZipArchive(to, System.IO.Compression.ZipArchiveMode.Create))
                foreach (var file in files)
                    using (var from = new FileStream(file.FullName, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                    using (var entry = zip.CreateEntry(file.Name).Open()) from.CopyTo(entry);
            File.Move(path + ".part", path);
            return Path.GetFileName(path);
        }

        /// <summary>Through Steam, so that its overlay, cloud and hours work as always.</summary>
        public void Play() => System.Diagnostics.Process.Start(new ProcessStartInfo("steam://rungameid/" + SteamId) { UseShellExecute = true });
    }
}

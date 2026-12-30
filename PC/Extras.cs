using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Text.RegularExpressions;

namespace PC
{
    /// <summary>What a player drops on the window: a zip with a game, a fan fight, Mad Mew Mew, art for the menus or saves. It finds out which and puts it into the launcher's own folder.</summary>
    internal static class Extras
    {
        public static string Games => Path.Combine(Start.Own, "games");
        public static string Fights => Path.Combine(Start.Own, "fights");
        public static string Mods => Path.Combine(Start.Own, "mods");
        public static string Look => Path.Combine(Start.Own, "look");

        public sealed class Result
        {
            public readonly List<string> Added = new List<string>(), Notes = new List<string>();
            public readonly List<FanFight> Fights = new List<FanFight>();
            public readonly List<Installed> Games = new List<Installed>();
            public Installed Saves; // it holds saves of this game, which are not touched here
        }

        /// <summary>Throws if there is nothing in it. `isMewMew` looks into a file without running it.</summary>
        public static Result Add(string path, Func<string, bool> isMewMew)
        {
            var result = new Result();
            string name = Path.GetFileName(path).ToLowerInvariant();
            if (name == "mmmp.exe" || name.EndsWith(".pck"))
            {
                Mod(result, to => File.Copy(path, to, true), isMewMew);
                return result;
            }
            ZipArchive zip = null;
            try { zip = ZipFile.OpenRead(path); _ = zip.Entries.Count; } // the list is only read when asked for
            catch (InvalidDataException) { zip?.Dispose(); throw new IOException(Path.GetFileName(path) + " is not a zip. Other kinds, such as .7z and .rar, must be unpacked and zipped first."); }
            using (zip)
            {
                var files = zip.Entries.Where(entry => entry.Name != "").Select(entry => new KeyValuePair<string, ZipArchiveEntry>(entry.FullName.Replace('\\', '/'), entry)).ToList();
                var taken = new List<string>();
                foreach (var data in files.Where(file => IsNamed(file.Key, "data.win")).OrderBy(file => file.Key.Count(letter => letter == '/')))
                {
                    var root = data.Key.Substring(0, data.Key.Length - "data.win".Length);
                    if (taken.Any(root.StartsWith)) continue; // a chapter of a game that is dealt with
                    if (Folder(result, files.Where(file => file.Key.StartsWith(root, StringComparison.Ordinal)).ToDictionary(file => file.Key.Substring(root.Length), file => file.Value), data.Value)) taken.Add(root);
                }
                foreach (var about in files.Where(file => IsNamed(file.Key, "fight.txt") && file.Value.Length < 100))
                {
                    var root = about.Key.Substring(0, about.Key.Length - "fight.txt".Length);
                    Page(result, files.Where(file => file.Key.StartsWith(root, StringComparison.Ordinal) && Regex.IsMatch(file.Key.Substring(root.Length), @"^(fight\.txt|index(\.[a-z.]+)?\.(html|js|wasm|pck))\z")).Select(file => file.Value).ToList());
                }
                var pack = files.FirstOrDefault(file => IsNamed(file.Key, "mewmew.pck") || IsNamed(file.Key, "mmmp.exe")).Value;
                if (pack != null) Mod(result, to => Unpack(pack, to), isMewMew);
                var picture = files.FirstOrDefault(file => IsNamed(file.Key, "mewmew_skin.png")).Value;
                if (picture != null && picture.Length < 5000000)
                {
                    Directory.CreateDirectory(Mods);
                    Unpack(picture, Path.Combine(Mods, "mewmew_skin.png"));
                    if (pack == null) result.Added.Add("Mad Mew Mew's picture");
                }
                var art = files.Select(file => file.Value).Where(entry => Regex.IsMatch(entry.Name, @"^game_[a-z0-9_]+\.(png|ttf)\z") && entry.Length < 5000000).ToList();
                if (art.Count > 0)
                {
                    Directory.CreateDirectory(Look);
                    foreach (var entry in art) Unpack(entry, Path.Combine(Look, entry.Name));
                    result.Added.Add("the art of the menus");
                }
            }
            if (result.Added.Count + result.Notes.Count > 0) return result;
            foreach (var game in Installed.Both)
            {
                try { game.ReadBackup(path); }
                catch (Exception e) when (e is IOException || e is InvalidDataException) { continue; }
                result.Saves = game;
                return result;
            }
            throw new IOException("There is nothing in " + Path.GetFileName(path) + " that the launcher knows. It takes the games, the fan fights, Mad Mew Mew and backups of saves.");
        }

        /// <summary>Until 0.5 the art and Mad Mew Mew lay beside the program. They are copied once, never over newer ones.</summary>
        public static void TakeOver(string beside)
        {
            foreach (var home in new[] { Look, Mods })
            {
                var old = new DirectoryInfo(Path.Combine(beside, Path.GetFileName(home)));
                if (!old.Exists) continue;
                Directory.CreateDirectory(home);
                foreach (var file in old.GetFiles().Where(file => home == Look ? Regex.IsMatch(file.Name, @"^game_[a-z0-9_]+\.(png|ttf)\z") : file.Name == "mewmew.pck" || file.Name == "mewmew_skin.png"))
                {
                    var to = Path.Combine(home, file.Name);
                    if (File.Exists(to)) continue;
                    file.CopyTo(to + ".new", true);
                    File.Move(to + ".new", to);
                }
            }
        }

        private static bool IsNamed(string path, string name) => path.Substring(path.LastIndexOf('/') + 1).Equals(name, StringComparison.OrdinalIgnoreCase);

        /// <summary>A folder with a data.win. False = nothing we know.</summary>
        private static bool Folder(Result result, Dictionary<string, ZipArchiveEntry> files, ZipArchiveEntry data)
        {
            Directory.CreateDirectory(Start.Own);
            var staged = Path.Combine(Start.Own, "unpacking");
            if (Directory.Exists(staged)) Directory.Delete(staged, true);
            Directory.CreateDirectory(staged);
            try
            {
                Room(data.Length);
                var first = Path.Combine(staged, "data.win");
                Unpack(data, first);
                var name = FanFight.NameIn(first);
                var fight = FanFight.All.FirstOrDefault(one => one.InternalName == name);
                // Many mods call themselves UNDERTALE too; only the game has all of its songs
                var game = name == "DELTARUNE" && files.Keys.Any(key => key.Equals("chapter1_windows/data.win", StringComparison.OrdinalIgnoreCase)) ? Installed.Deltarune
                    : name == "UNDERTALE" && files.Keys.Count(key => Regex.IsMatch(key, @"^mus_[^/]*\.ogg\z")) >= 20 ? Installed.Undertale : null;
                if (fight == null && game == null) return false;
                if (game?.Folder != null) { result.Notes.Add(game.Process + " is here already, so that copy was left out."); return true; }
                Room(files.Values.Sum(entry => entry.Length));
                foreach (var file in files.Where(file => file.Value != data && (fight == null || !Regex.IsMatch(file.Key, @"\.(exe|dll)\z", RegexOptions.IgnoreCase)))) Unpack(file.Value, Inside(staged, file.Key));
                var home = fight != null ? Path.Combine(Fights, fight.Id) : Path.Combine(Games, game.Id);
                Replace(staged, home);
                if (fight != null) { fight.Find(home); result.Fights.Add(fight); result.Added.Add(fight.Name); }
                else { game.Find(home); result.Games.Add(game); result.Added.Add(game.Process); }
                return true;
            }
            finally { if (Directory.Exists(staged)) try { Directory.Delete(staged, true); } catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { } } // the next one tries again
        }

        /// <summary>A fan fight that is a page.</summary>
        private static void Page(Result result, List<ZipArchiveEntry> files)
        {
            var staged = Path.Combine(Start.Own, "unpacking");
            if (Directory.Exists(staged)) Directory.Delete(staged, true);
            Directory.CreateDirectory(staged);
            try
            {
                Room(files.Sum(entry => entry.Length));
                foreach (var file in files) Unpack(file, Path.Combine(staged, file.Name));
                var folder = "";
                var fight = FanFight.All.FirstOrDefault(one => { if (!one.IsPage) return false; folder = one.Folder; var is_ = one.Find(staged); one.Folder = folder; return is_; });
                if (fight == null) return;
                var home = Path.Combine(Fights, fight.Id);
                Replace(staged, home);
                fight.Find(home);
                result.Fights.Add(fight);
                result.Added.Add(fight.Name);
            }
            finally { if (Directory.Exists(staged)) try { Directory.Delete(staged, true); } catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { } }
        }

        private static void Mod(Result result, Action<string> bring, Func<string, bool> isMewMew)
        {
            Directory.CreateDirectory(Mods);
            string home = Path.Combine(Mods, "mewmew.pck"), fresh = home + ".new";
            try
            {
                bring(fresh);
                if (!isMewMew(fresh)) throw new IOException("That is not a usable Mad Mew Mew file.");
                if (File.Exists(home)) File.Replace(fresh, home, null); else File.Move(fresh, home);
            }
            finally { File.Delete(fresh); }
            result.Added.Add("Mad Mew Mew");
        }

        /// <summary>Where a file of the zip goes. Its name may not lead out of the folder.</summary>
        private static string Inside(string folder, string name)
        {
            var parts = name.Split('/');
            if (parts.Any(part => part == "" || part == ".." || part.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0)) throw new IOException("That zip has a file with a name that cannot be used: " + name);
            var path = Path.GetFullPath(Path.Combine(folder, Path.Combine(parts)));
            if (!path.StartsWith(folder + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase)) throw new IOException("That zip has a file with a name that cannot be used: " + name);
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            return path;
        }

        /// <summary>No more than the zip says it is, whatever it unpacks to.</summary>
        private static void Unpack(ZipArchiveEntry entry, string path)
        {
            long left = entry.Length;
            using (var from = entry.Open())
            using (var to = File.Create(path))
            {
                var some = new byte[1 << 17];
                for (int n; (n = from.Read(some, 0, some.Length)) > 0;)
                {
                    if ((left -= n) < 0) break;
                    to.Write(some, 0, n);
                }
            }
            if (left != 0) throw new IOException(entry.Name + " in that zip is damaged.");
        }

        private static void Room(long needed)
        {
            var free = new DriveInfo(Path.GetPathRoot(Path.GetFullPath(Start.Own))).AvailableFreeSpace;
            if (needed + 200000000 > free) throw new IOException("That needs " + (needed / 1000000 + 200) + " MB and " + free / 1000000 + " MB is free.");
        }

        /// <summary>The old one goes only when the new one is in its place.</summary>
        private static void Replace(string fresh, string home)
        {
            var old = home + ".old";
            Directory.CreateDirectory(Path.GetDirectoryName(home));
            if (Directory.Exists(old)) Directory.Delete(old, true);
            if (Directory.Exists(home)) Directory.Move(home, old);
            try { Directory.Move(fresh, home); }
            catch { if (Directory.Exists(old)) Directory.Move(old, home); throw; }
            try { if (Directory.Exists(old)) Directory.Delete(old, true); } catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { }
        }
    }
}

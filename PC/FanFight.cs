using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Web.Script.Serialization;

namespace PC
{
    /// <summary>A battle game made by fans, added with its creator's permission: the player's own copy, run by our engine. The list is that of the phone apps (fights.json).</summary>
    internal sealed class FanFight
    {
        public string Id, Name, InternalName, Folder; // Folder null = not added
        public bool IsRunning;
        /// <summary>A page with an engine of its own (tools/cats) instead of a data.win. Its fight.txt has the fight's id.</summary>
        public bool IsPage => InternalName == "";

        public static readonly List<FanFight> All = new List<FanFight>();
        public static FanFight With(string id) => All.FirstOrDefault(fight => fight.Id == id);

        public static void Load(string list, Func<string, string> chosen)
        {
            foreach (var one in new JavaScriptSerializer().Deserialize<List<Dictionary<string, string>>>(File.ReadAllText(list, Encoding.UTF8)))
            {
                var fight = new FanFight { Id = one["id"], Name = one["name"], InternalName = one["internalName"] };
                All.Add(fight);
                if (!fight.Find(chosen(fight.Id))) fight.Find(Path.Combine(Extras.Fights, fight.Id));
            }
        }

        /// <summary>Takes the folder if it is of this fight. Nothing changes otherwise.</summary>
        public bool Find(string folder)
        {
            try
            {
                if (string.IsNullOrEmpty(folder)) return false;
                if (IsPage ? !File.Exists(Path.Combine(folder, "index.pck")) || File.ReadAllText(Path.Combine(folder, "fight.txt")).Trim() != Id : NameIn(Path.Combine(folder, "data.win")) != InternalName) return false;
                Folder = folder;
                return true;
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException || e is ArgumentException || e is NotSupportedException) { return false; }
        }

        /// <summary>The internal name that GameMaker writes at the start of a data.win, or null.</summary>
        public static string NameIn(string path)
        {
            if (!File.Exists(path)) return null;
            using (var file = new BinaryReader(new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite)))
            {
                if (file.BaseStream.Length < 64 || Encoding.ASCII.GetString(file.ReadBytes(4)) != "FORM") return null;
                file.ReadUInt32();
                if (Encoding.ASCII.GetString(file.ReadBytes(4)) != "GEN8") return null;
                file.BaseStream.Position = 16 + 40;
                var at = file.ReadUInt32();
                if (at < 4 || at + 1 > file.BaseStream.Length) return null;
                file.BaseStream.Position = at - 4; // its length is before the text
                var length = file.ReadUInt32();
                return length > 100 || at + length > file.BaseStream.Length ? null : Encoding.UTF8.GetString(file.ReadBytes((int) length));
            }
        }

        /// <summary>Where the engine keeps its saves. The first time they are a copy of those of the fight's own program, which stay as they are.</summary>
        public string Saves()
        {
            var saves = Path.Combine(Start.Own, "fight-saves", Id);
            if (Directory.Exists(saves)) return saves;
            var fresh = saves + ".new";
            Directory.CreateDirectory(fresh);
            var before = new DirectoryInfo(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), InternalName));
            if (before.Exists) foreach (var file in before.GetFiles().Where(file => file.Length < 1000000)) file.CopyTo(Path.Combine(fresh, file.Name), true);
            Directory.Move(fresh, saves);
            return saves;
        }
    }
}

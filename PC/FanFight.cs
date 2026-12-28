using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Web.Script.Serialization;

namespace PC
{
    /// <summary>A battle game made by fans, added with its creator's permission: the player's own Windows copy, only started. The list is that of the phone apps (fights.json).</summary>
    internal sealed class FanFight
    {
        public string Id, Name, InternalName, Folder; // Folder null = not added
        private string program;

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

        /// <summary>Takes the folder if its data.win is of this fight and there is one program beside it. Nothing changes otherwise.</summary>
        public bool Find(string folder)
        {
            try
            {
                if (string.IsNullOrEmpty(folder) || NameIn(Path.Combine(folder, "data.win")) != InternalName) return false;
                var found = ProgramIn(folder);
                if (found == null) return false;
                Folder = folder;
                program = found;
                return true;
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException || e is ArgumentException || e is NotSupportedException) { return false; }
        }

        /// <summary>The one program in a folder, or null.</summary>
        public static string ProgramIn(string folder)
        {
            var programs = Directory.GetFiles(folder, "*.exe").Where(file => !Path.GetFileName(file).StartsWith("unins", StringComparison.OrdinalIgnoreCase)).ToArray();
            return programs.Length == 1 ? programs[0] : null;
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

        public bool IsRunning
        {
            get
            {
                if (program == null) return false;
                var found = Process.GetProcessesByName(Path.GetFileNameWithoutExtension(program));
                foreach (var one in found) one.Dispose();
                return found.Length > 0;
            }
        }

        public void Play()
        {
            if (IsRunning) return;
            if (!Find(Folder)) throw new IOException(Name + " is not in its folder any more. Choose it again in Settings.");
            using (Process.Start(new ProcessStartInfo(program) { WorkingDirectory = Folder, UseShellExecute = true })) { }
        }
    }
}

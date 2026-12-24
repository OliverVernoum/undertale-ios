using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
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
            try { Steam(); DiscordFrames(); File.WriteAllText(said, "fine"); return 0; }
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

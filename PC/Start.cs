using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Reflection;
using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Windows.Forms;

namespace PC
{
    /// <summary>Launcher.exe is the only file. The page, WebView2's libraries and the engine are inside it (parts.zip) and unpacked once into the launcher's own folder.
    /// "Launcher.exe --engine ..." is the same program as the engine: a fight that breaks does not take the menus along.</summary>
    internal static class Start
    {
        public static readonly string Own = Environment.GetEnvironmentVariable("LAUNCHER_FOLDER") ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "UndertaleDeltaruneLauncher");
        public static string Parts { get; private set; }

        [STAThread]
        private static int Main(string[] arguments)
        {
            try
            {
                using (var parts = Assembly.GetExecutingAssembly().GetManifestResourceStream("parts.zip")) Parts = Unpack(parts, Path.Combine(Own, "program"));
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException || e is InvalidDataException)
            {
                MessageBox.Show("The launcher could not unpack itself into\n" + Own + "\n\n" + e.Message, "UNDERTALE and DELTARUNE");
                return 1;
            }
            AppDomain.CurrentDomain.AssemblyResolve += (sender, e) =>
            {
                var file = Path.Combine(Parts, new AssemblyName(e.Name).Name + ".dll");
                return File.Exists(file) ? Assembly.LoadFrom(file) : null;
            };
            return arguments.FirstOrDefault() == "--engine" ? Engine(arguments.Skip(1).ToArray()) : Menus(arguments);
        }

        [MethodImpl(MethodImplOptions.NoInlining)] // it needs WebView2's libraries, which are found from here on
        private static int Menus(string[] arguments) => Program.Run(arguments);

        /// <summary>Into a folder named after what is in it. Looks at every file each time: one may be half written, or gone.</summary>
        public static string Unpack(Stream parts, string home)
        {
            string folder;
            using (var hash = SHA256.Create()) folder = Path.Combine(home, BitConverter.ToString(hash.ComputeHash(parts), 0, 8).Replace("-", "").ToLowerInvariant());
            parts.Position = 0;
            using (var one = new Mutex(false, "UndertaleDeltaruneLauncher.unpack"))
            {
                try { one.WaitOne(); } catch (AbandonedMutexException) { }
                try
                {
                    using (var zip = new ZipArchive(parts, ZipArchiveMode.Read))
                        foreach (var entry in zip.Entries.Where(entry => entry.Name != ""))
                        {
                            var file = new FileInfo(Path.Combine(folder, entry.FullName));
                            if (file.Exists && file.Length == entry.Length) continue;
                            file.Directory.Create();
                            entry.ExtractToFile(file.FullName, true);
                        }
                    foreach (var old in Directory.GetDirectories(home).Where(old => old != folder)) try { Directory.Delete(old, true); } catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { } // still in use
                }
                finally { one.ReleaseMutex(); }
            }
            return folder;
        }

        // ===[ The engine ]===

        [DllImport("kernel32.dll", SetLastError = true)] private static extern bool SetDefaultDllDirectories(uint which);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] private static extern IntPtr AddDllDirectory(string folder);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] private static extern IntPtr LoadLibrary(string path);
        [DllImport("kernel32.dll", CharSet = CharSet.Ansi)] private static extern IntPtr GetProcAddress(IntPtr library, string name);
        [UnmanagedFunctionPointer(CallingConvention.Cdecl)] private delegate int Main_(int count, IntPtr[] words);

        private static int Engine(string[] words)
        {
            SetDefaultDllDirectories(0x800 | 0x400); // Windows' own and ours: never what lies beside a downloaded program
            AddDllDirectory(Parts);
            var library = LoadLibrary(Path.Combine(Parts, "engine.dll"));
            if (library == IntPtr.Zero) return 3;
            var main = Marshal.GetDelegateForFunctionPointer<Main_>(GetProcAddress(library, "engine"));
            var texts = words.Select(word => { var bytes = Encoding.UTF8.GetBytes(word + "\0"); var text = Marshal.AllocHGlobal(bytes.Length); Marshal.Copy(bytes, 0, text, bytes.Length); return text; }).ToArray();
            int result = 3;
            var thread = new Thread(() => result = main(texts.Length, texts), 16 << 20); // a program of .NET has less room on its stack than the engine is used to
            thread.SetApartmentState(ApartmentState.STA);
            thread.Start();
            thread.Join();
            return result;
        }

        /// <summary>This program once more, as the engine.</summary>
        public static ProcessStartInfo AsEngine(params string[] words) =>
            new ProcessStartInfo(Application.ExecutablePath, "--engine " + string.Join(" ", words.Select(word => "\"" + word + "\""))) { UseShellExecute = false, CreateNoWindow = true };
    }
}

using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Pipes;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;

namespace PC
{
    /// <summary>
    /// Rich Presence through the pipe that the Discord app on this PC listens on: frames of a kind, a length and JSON.
    /// It needs no account and no password; the application ID only says which name and pictures Discord shows.
    /// </summary>
    internal sealed class Discord : IDisposable
    {
        private const int Handshake = 0, Frame = 1, Close = 2, Ping = 3, Pong = 4;
        private readonly object gate = new object();
        private readonly AutoResetEvent wake = new AutoResetEvent(false);
        private readonly Action<string> tell;
        private readonly string pipes;
        private string id, details, state;
        private long start;
        private volatile bool stopped;
        private string status;

        /// <param name="tell">Gets "off", "none" (no ID), "waiting" (no Discord) or "on", on another thread.</param>
        public Discord(Action<string> tell, string pipes = "discord-ipc-")
        {
            this.tell = tell;
            this.pipes = pipes;
            new Thread(Run) { IsBackground = true, Name = "Discord" }.Start();
        }

        /// <param name="id">Null or empty shows nothing.</param>
        public void Show(string id, string details, string state, long start)
        {
            lock (gate) { this.id = id; this.details = details; this.state = state; this.start = start; }
            wake.Set();
        }

        public static bool IsId(string id) => id != null && Regex.IsMatch(id, "^[0-9]{17,20}$");

        public void Dispose() { stopped = true; wake.Set(); }

        private void Run()
        {
            while (!stopped)
            {
                string now;
                lock (gate) now = id;
                if (!IsId(now)) { Say(now == null ? "off" : "none"); wake.WaitOne(); continue; }
                try
                {
                    using (var pipe = Connect())
                        if (pipe != null) { Talk(pipe, now); continue; }
                    Say("waiting");
                }
                catch (Exception e) when (e is IOException || e is TimeoutException || e is ObjectDisposedException || e is InvalidOperationException || e is UnauthorizedAccessException) { Say("waiting"); }
                if (!stopped) wake.WaitOne(15000); // Discord may be started later
            }
        }

        private void Say(string now) { if (now != status) tell(status = now); }

        private NamedPipeClientStream Connect()
        {
            for (int i = 0; i < 10; i++)
            {
                var pipe = new NamedPipeClientStream(".", pipes + i, PipeDirection.InOut, PipeOptions.Asynchronous);
                try { pipe.Connect(200); return pipe; } catch (Exception e) when (e is IOException || e is TimeoutException || e is UnauthorizedAccessException) { pipe.Dispose(); }
            }
            return null;
        }

        private void Talk(Stream pipe, string mine)
        {
            Write(pipe, Handshake, new Dictionary<string, object> { ["v"] = 1, ["client_id"] = mine });
            if (Read(pipe, out _) != Frame) throw new IOException("refused"); // an unknown ID, for one
            Say("on");
            string last = null;
            while (!stopped)
            {
                Dictionary<string, object> activity = null;
                string key;
                lock (gate)
                {
                    if (id == mine && !string.IsNullOrEmpty(details))
                    {
                        activity = new Dictionary<string, object> { ["details"] = Fit(details), ["timestamps"] = new Dictionary<string, object> { ["start"] = start } };
                        if (!string.IsNullOrEmpty(state)) activity["state"] = Fit(state);
                    }
                    key = id + "\n" + details + "\n" + state + "\n" + start;
                }
                if (key != last)
                {
                    Write(pipe, Frame, new Dictionary<string, object> { ["cmd"] = "SET_ACTIVITY", ["nonce"] = Guid.NewGuid().ToString(),
                        ["args"] = new Dictionary<string, object> { ["pid"] = System.Diagnostics.Process.GetCurrentProcess().Id, ["activity"] = activity } });
                    int kind = Read(pipe, out var body);
                    while (kind == Ping) { WriteBytes(pipe, Pong, body); kind = Read(pipe, out body); }
                    if (kind == Close) throw new IOException("closed");
                    last = key;
                }
                if (activity == null) return; // switched off, or another ID: this connection has said so
                wake.WaitOne(4000); // Discord takes five changes in 20 seconds
                Thread.Sleep(250);
            }
        }

        private static string Fit(string text) => text.Length < 2 ? text + "  " : text.Length > 128 ? text.Substring(0, 128) : text; // what Discord accepts

        internal static void Write(Stream to, int kind, object body) => WriteBytes(to, kind, Encoding.UTF8.GetBytes(new JavaScriptSerializer().Serialize(body)));

        private static void WriteBytes(Stream to, int kind, byte[] body)
        {
            var whole = new byte[8 + body.Length];
            BitConverter.GetBytes(kind).CopyTo(whole, 0);
            BitConverter.GetBytes(body.Length).CopyTo(whole, 4);
            body.CopyTo(whole, 8);
            to.Write(whole, 0, whole.Length);
            to.Flush();
        }

        internal static int Read(Stream from, out byte[] body)
        {
            var head = Exactly(from, 8);
            int length = BitConverter.ToInt32(head, 4);
            if (length < 0 || length > 1 << 20) throw new IOException("not Discord");
            body = Exactly(from, length);
            return BitConverter.ToInt32(head, 0);
        }

        private static byte[] Exactly(Stream from, int count)
        {
            var bytes = new byte[count];
            for (int at = 0; at < count;)
            {
                var reading = from.ReadAsync(bytes, at, count - at);
                if (!reading.Wait(10000)) throw new TimeoutException();
                if (reading.Result == 0) throw new IOException("closed");
                at += reading.Result;
            }
            return bytes;
        }
    }
}

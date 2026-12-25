package com.oliververnoum.undertaleport;

import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.*;
import java.util.concurrent.atomic.AtomicBoolean;

/** A page for a computer on the same network, for a television that cannot choose files. It runs only while its screen is open,
 *  and takes nothing without the code from that screen. No Android in here: tests/ReceiveTest.java runs on a computer. */
final class Receive implements Closeable {
    interface Handler {
        /** The largest file of this kind in bytes, or -1 for a kind that is not taken. */
        long limit(String kind);
        /** Returns what to tell the sender. */
        String take(String kind, String name, InputStream body, long length) throws IOException;
        /** A file to fetch, null if there is none of that name. */
        byte[] give(String what) throws IOException;
    }

    private static final int TRIES = 10;

    final String code = String.format(Locale.ROOT, "%06d", new SecureRandom().nextInt(1_000_000));
    private final ServerSocket server;
    private final Handler handler;
    private final Set<Socket> open = Collections.synchronizedSet(new HashSet<>());
    private final AtomicBoolean taking = new AtomicBoolean();
    private int wrong;

    Receive(int port, Handler handler) throws IOException {
        this.handler = handler;
        ServerSocket first;
        try { first = new ServerSocket(port); } catch (IOException taken) { first = new ServerSocket(0); }
        server = first;
        new Thread(() -> {
            while (!server.isClosed()) try {
                Socket socket = server.accept();
                if (open.size() >= 8) { socket.close(); continue; }
                open.add(socket);
                new Thread(() -> serve(socket), "receive-one").start();
            } catch (IOException closed) { /* or one that went away */ }
        }, "receive").start();
    }

    int port() { return server.getLocalPort(); }

    @Override public void close() {
        try { server.close(); } catch (IOException e) { /* gone */ }
        synchronized (open) { for (Socket socket : open) try { socket.close(); } catch (IOException e) { /* gone */ } }
    }

    /** This television's address in the home network, null if it has none. */
    static String address() {
        try {
            String other = null;
            for (NetworkInterface net : Collections.list(NetworkInterface.getNetworkInterfaces())) for (InetAddress a : Collections.list(net.getInetAddresses()))
                if (a instanceof Inet4Address && a.isSiteLocalAddress()) {
                    if (net.getName().startsWith("wlan") || net.getName().startsWith("eth")) return a.getHostAddress();
                    other = a.getHostAddress();
                }
            return other;
        } catch (SocketException e) { return null; }
    }

    private static String line(InputStream in) throws IOException {
        StringBuilder line = new StringBuilder();
        for (int c; (c = in.read()) != '\n';) {
            if (c < 0 || line.length() > 4000) throw new IOException("not a request");
            if (c != '\r') line.append((char) c);
        }
        return line.toString();
    }

    private synchronized String refused(String given) {
        if (wrong >= TRIES) return "Too many wrong codes. Close that screen on the TV and open it again.";
        if (code.equals(given)) return null;
        wrong++;
        return "That is not the code on the TV.";
    }

    private void serve(Socket socket) {
        try (Socket s = socket) {
            s.setSoTimeout(30000);
            InputStream in = new BufferedInputStream(s.getInputStream(), 1 << 16);
            OutputStream out = s.getOutputStream();
            String[] first = line(in).split(" ");
            Map<String, String> headers = new HashMap<>();
            for (String l; !(l = line(in)).isEmpty();) {
                int at = l.indexOf(':');
                if (at > 0) headers.put(l.substring(0, at).trim().toLowerCase(Locale.ROOT), l.substring(at + 1).trim());
                if (headers.size() > 60) return;
            }
            if (first.length < 2) return;
            String method = first[0], path = first[1];
            if (method.equals("GET") && path.equals("/")) { answer(out, 200, "text/html; charset=utf-8", PAGE); return; }
            // A header of our own: a page from elsewhere cannot send it without asking first, and gets no answer to that.
            String no = refused(headers.get("x-code"));
            if (no != null) { answer(out, 403, "text/plain; charset=utf-8", no); return; }
            if (method.equals("GET") && path.equals("/check")) answer(out, 200, "text/plain", "fine");
            else if (method.equals("GET") && path.startsWith("/get/")) {
                byte[] file = handler.give(path.substring(5));
                if (file == null) answer(out, 404, "text/plain; charset=utf-8", "There is nothing to get yet.");
                else answer(out, 200, "application/octet-stream", file);
            } else if (method.equals("PUT") && path.startsWith("/put/")) put(path.substring(5), headers, in, out);
            else answer(out, 404, "text/plain", "no");
        } catch (IOException | RuntimeException e) { /* that one is gone, the screen stays */
        } finally { open.remove(socket); }
    }

    private void put(String kind, Map<String, String> headers, InputStream in, OutputStream out) throws IOException {
        long limit = handler.limit(kind), length;
        try { length = Long.parseLong(headers.getOrDefault("content-length", "")); } catch (NumberFormatException e) { length = -1; }
        String plain = "text/plain; charset=utf-8";
        if (limit < 0) { answer(out, 404, plain, "This is not taken here."); return; }
        if (length < 0) { answer(out, 411, plain, "The size is missing."); return; }
        if (length > limit) { answer(out, 413, plain, "That file is too large, or the TV has too little free space."); return; }
        if (!taking.compareAndSet(false, true)) { answer(out, 409, plain, "Another file is still coming in."); return; }
        try {
            Body body = new Body(in, length);
            String said;
            int status = 200;
            try { said = handler.take(kind, URLDecoder.decode(headers.getOrDefault("x-name", ""), "UTF-8"), body, length); }
            catch (IOException | RuntimeException e) { said = "That did not work: " + e.getMessage(); status = 422; }
            // What was not read, so that the answer arrives
            byte[] rest = new byte[1 << 16];
            try { while (body.read(rest, 0, rest.length) > 0) {} } catch (EOFException half) { /* said above */ }
            answer(out, status, plain, said);
        } finally { taking.set(false); }
    }

    private static void answer(OutputStream out, int status, String type, String text) throws IOException { answer(out, status, type, text.getBytes(StandardCharsets.UTF_8)); }

    private static void answer(OutputStream out, int status, String type, byte[] body) throws IOException {
        out.write(("HTTP/1.1 " + status + " .\r\nContent-Type: " + type + "\r\nContent-Length: " + body.length
            + "\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\n").getBytes(StandardCharsets.US_ASCII));
        out.write(body);
        out.flush();
    }

    /** As much as was announced and no more. One that stops early is an error, so that half a file is not taken for a whole one. */
    private static final class Body extends InputStream {
        private final InputStream in;
        private long left;
        Body(InputStream in, long length) { this.in = in; left = length; }
        @Override public int read() throws IOException {
            byte[] one = new byte[1];
            return read(one, 0, 1) < 0 ? -1 : one[0] & 255;
        }
        @Override public int read(byte[] to, int from, int most) throws IOException {
            if (left <= 0) return -1;
            int n = in.read(to, from, (int) Math.min(most, left));
            if (n < 0) throw new EOFException("The file did not arrive whole.");
            left -= n;
            return n;
        }
        @Override public void close() {} // the connection still has to carry the answer
    }

    private static final String PAGE = "<!doctype html><meta charset=utf-8><meta name=viewport content='width=device-width,initial-scale=1'><title>Send to the TV</title>"
        + "<style>body{font:18px sans-serif;background:#000;color:#fff;max-width:34em;margin:auto;padding:1em}fieldset{border:3px solid #fff;margin:1em 0}"
        + "input,button{font:inherit;margin:.3em 0;max-width:100%}button{background:#000;color:#ff8c1e;border:3px solid #ff8c1e;padding:.3em 1em}#say{color:#ff0;white-space:pre-wrap}</style>"
        + "<h1>Send to the TV</h1><p>Code on the TV: <input id=code inputmode=numeric maxlength=6 size=8 autocomplete=off></p><p id=say></p><div id=list></div><script>"
        + "const say=t=>document.getElementById('say').textContent=t,code=()=>document.getElementById('code').value.trim();"
        + "function box(title,note){const f=document.createElement('fieldset');f.innerHTML='<legend></legend><p></p>';f.firstChild.textContent=title;f.lastChild.textContent=note;document.getElementById('list').append(f);return f}"
        + "function send(f,title,kind,accept,many){const l=document.createElement('p'),i=document.createElement('input'),b=document.createElement('button');l.textContent=title;i.type='file';i.accept=accept;i.multiple=many;b.textContent='Send';f.append(l,i,b);"
        + "b.onclick=async()=>{if(!i.files.length)return say('Choose a file first.');try{const c=await fetch('/check',{headers:{'X-Code':code()}});if(!c.ok)return say(await c.text())}catch(e){return say('The TV does not answer. Is that screen still open?')}"
        + "for(const file of i.files){const ok=await new Promise(done=>{const x=new XMLHttpRequest();x.open('PUT','/put/'+kind);x.setRequestHeader('X-Code',code());x.setRequestHeader('X-Name',encodeURIComponent(file.name));"
        + "x.upload.onprogress=e=>say(file.name+': '+Math.floor(100*e.loaded/e.total)+'%');x.onload=()=>{say(x.responseText);done(x.status==200)};x.onerror=()=>{say('The connection broke. Is that screen still open?');done(false)};x.send(file)});if(!ok)break}}}"
        + "function fetchFile(f,title,what,name){const b=document.createElement('button');b.textContent=title;f.append(b,' ');b.onclick=async()=>{const r=await fetch('/get/'+what,{headers:{'X-Code':code()}});if(!r.ok)return say(await r.text());"
        + "const a=document.createElement('a');a.href=URL.createObjectURL(await r.blob());a.download=name;a.click()}}"
        + "let f=box('Games','Zip the game folder of your own copy, and send the zip.');send(f,'UNDERTALE (version 1.08 for Windows)','undertale','.zip',false);send(f,'DELTARUNE (one zip or several)','deltarune','.zip',true);"
        + "for(const [g,id] of [['UNDERTALE','undertale'],['DELTARUNE','deltarune']]){f=box(g+' saves','The save files, or a zip of them. The saves on the TV are backed up first.');send(f,'To the TV','saves-'+id,'',true);fetchFile(f,'Get the saves from the TV',id+'.zip',g+' saves.zip')}"
        + "f=box('UNDERTALE mod files','Only if you use them.');['Colour mod','Mad Mew Mew (mewmew.pck)','Border mod','Her picture (PNG)'].forEach((t,i)=>send(f,t,'mod'+i,'',false));"
        + "f=box('Error report','What the app did last, as a text file.');fetchFile(f,'Get the report','report.txt','Undertale report.txt')</script>";
}

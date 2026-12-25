package com.oliververnoum.undertaleport;

import java.io.*;
import java.net.*;

/** java -cp out com.oliververnoum.undertaleport.ReceiveTest */
public final class ReceiveTest {
    static void same(Object a, Object b) { if (!java.util.Objects.equals(a, b)) throw new AssertionError(a + " instead of " + b); }

    static String got = "";
    static int port;

    /** The whole answer's status and text. `length` null = the true one. */
    static String ask(String method, String path, String code, String body, String length) throws IOException {
        try (Socket socket = new Socket("127.0.0.1", port)) {
            socket.setSoTimeout(5000);
            String head = method + " " + path + " HTTP/1.1\r\n" + (code == null ? "" : "X-Code: " + code + "\r\n") + "X-Name: a%20b.zip\r\n"
                + (body == null ? "" : "Content-Length: " + (length == null ? "" + body.length() : length) + "\r\n") + "\r\n";
            socket.getOutputStream().write((head + (body == null ? "" : body)).getBytes("US-ASCII"));
            socket.shutdownOutput();
            String all = new String(all(socket.getInputStream()), "UTF-8");
            return all.substring(9, 12) + " " + all.substring(all.indexOf("\r\n\r\n") + 4);
        }
    }

    static byte[] all(InputStream in) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        GameZip.copy(in, out, null);
        return out.toByteArray();
    }

    public static void main(String[] args) throws IOException {
        Receive.Handler handler = new Receive.Handler() {
            public long limit(String kind) { return kind.equals("x") || kind.equals("bad") ? 10 : -1; }
            public String take(String kind, String name, InputStream body, long length) throws IOException {
                if (kind.equals("bad")) throw new IOException("no good");
                got = name + ":" + new String(all(body), "US-ASCII");
                return "in";
            }
            public byte[] give(String what) { return what.equals("y") ? "why".getBytes() : null; }
        };
        try (Receive server = new Receive(0, handler)) {
            port = server.port();
            String code = server.code, wrong = code.equals("000000") ? "000001" : "000000";
            same(code.matches("\\d{6}"), true);
            same(ask("GET", "/", null, null, null).startsWith("200 <!doctype"), true);
            same(ask("PUT", "/put/x", null, "hello", null).startsWith("403"), true);
            same(ask("PUT", "/put/x", wrong, "hello", null).startsWith("403"), true);
            same(got, "");
            same(ask("PUT", "/put/x", code, "hello", null), "200 in");
            same(got, "a b.zip:hello");
            got = "";
            same(ask("PUT", "/put/x", code, "hello world", null).startsWith("413"), true);
            same(ask("PUT", "/put/z", code, "hi", null).startsWith("404"), true);
            same(ask("PUT", "/put/x", code, "hi", "-1").startsWith("411"), true);
            same(ask("PUT", "/put/x", code, "hi", "9").startsWith("422 That did not work: The file did not arrive whole"), true);
            same(got, "");
            same(ask("PUT", "/put/bad", code, "hello", null), "422 That did not work: no good");
            same(ask("GET", "/get/y", code, null, null), "200 why");
            same(ask("GET", "/get/../y", code, null, null).startsWith("404"), true);
            for (int i = 0; i < 10; i++) ask("GET", "/check", wrong, null, null);
            same(ask("GET", "/check", code, null, null).startsWith("403 Too many"), true);
        }
        try { ask("GET", "/", null, null, null); throw new AssertionError("still open"); } catch (ConnectException closed) {}
        System.out.println("Receive fine");
    }
}

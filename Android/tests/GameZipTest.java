package com.oliververnoum.undertaleport;

import java.io.*;
import java.nio.file.*;
import java.util.zip.*;

/** java -cp out com.oliververnoum.undertaleport.GameZipTest [real.zip...]: without files, made-up ones. */
public final class GameZipTest {
    static void same(Object a, Object b) { if (!java.util.Objects.equals(a, b)) throw new AssertionError(a + " instead of " + b); }

    static String add(File game, String... files) {
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        try (ZipOutputStream zip = new ZipOutputStream(bytes)) {
            for (int i = 0; i < files.length; i += 2) { zip.putNextEntry(new ZipEntry(files[i])); zip.write(files[i + 1].getBytes()); }
        } catch (IOException e) { throw new UncheckedIOException(e); }
        return add(game, new ByteArrayInputStream(bytes.toByteArray()));
    }

    static String add(File game, InputStream zip) {
        // In the made-up files the text is the name
        try (InputStream in = zip) { return "" + GameZip.add(in, game, f -> f.length() < 100 ? text(f.getParentFile(), f.getName()) : "DELTARUNE", null); }
        catch (IOException e) { return e.getMessage(); }
    }

    static String text(File game, String path) {
        try { return new String(Files.readAllBytes(new File(game, path).toPath())); } catch (IOException e) { throw new UncheckedIOException(e); }
    }

    public static void main(String[] zips) throws IOException {
        File game = new File(Files.createTempDirectory("zip").toFile(), "deltarune");
        for (String zip : zips) System.out.println(zip + ": " + add(game, new FileInputStream(zip)));
        if (zips.length > 0) { System.out.println(game); return; }
        same(GameZip.place("data.win"), "data.win");
        same(GameZip.place("DELTARUNE-for-Android/deltarune/data.win"), "data.win");
        same(GameZip.place("A/B/Chapter6_Windows/lang/en.json"), "chapter6_windows/lang/en.json");
        same(GameZip.place("DELTARUNE\\chapter12_windows\\DATA.WIN"), "chapter12_windows/data.win");
        same(GameZip.place("x/mus/a.ogg"), "mus/a.ogg");
        for (String no : new String[] { "x/DELTARUNE.exe", "chapter1_windows/../../x", "__MACOSX/chapter1_windows/._data.win", "readme.txt", "chapter1_windows/" }) same(GameZip.place(no), null);
        same(add(game, "g/deltarune/data.win", "Deltarune 1", "g/deltarune/chapter5_windows/data.win", "DELTARUNE Chapter 5", "../evil.txt", "x"), "2");
        same(add(game, "chapter6_windows/data.win", "DELTARUNE Chapter 6", "data.win", "Deltarune 2"), "2"); // a new chapter with its new chapter select
        same(text(game, "data.win") + text(game, "chapter5_windows/data.win"), "Deltarune 2DELTARUNE Chapter 5");
        same(add(game, "chapter6_windows/data.win", "").startsWith("Chapter 6 cannot be read"), true);
        same(add(game, "data.win", "UNDERTALE"), "The game's data.win is not from DELTARUNE but from UNDERTALE.");
        same(text(game, "data.win") + text(game, "chapter6_windows/data.win"), "Deltarune 2DELTARUNE Chapter 6");
        same(new File(game, "chapter6_windows").list().length, 1); // no leftovers
        same(add(game, "photo.jpg", "x"), "There is no DELTARUNE in that file.");
        System.out.println("GameZip fine");
    }
}

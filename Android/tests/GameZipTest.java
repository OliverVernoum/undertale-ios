package com.oliververnoum.undertaleport;

import java.io.*;
import java.nio.file.*;
import java.util.zip.*;

/** java -cp out com.oliververnoum.undertaleport.GameZipTest [real.zip...]: without files, made-up ones. */
public final class GameZipTest {
    static void same(Object a, Object b) { if (!java.util.Objects.equals(a, b)) throw new AssertionError(a + " instead of " + b); }

    static String place(String name) { return GameZip.place(name, true); }

    static String add(File game, String... files) {
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        try (ZipOutputStream zip = new ZipOutputStream(bytes)) {
            for (int i = 0; i < files.length; i += 2) { zip.putNextEntry(new ZipEntry(files[i])); zip.write(files[i + 1].getBytes()); }
        } catch (IOException e) { throw new UncheckedIOException(e); }
        return add(game, new ByteArrayInputStream(bytes.toByteArray()));
    }

    static String add(File game, InputStream zip) {
        // In the made-up files the text is the name
        try (InputStream in = zip) { return "" + GameZip.add(in, game, game.getName().equals("deltarune"), f -> f.length() < 100 ? text(f.getParentFile(), f.getName()) : "DELTARUNE", null); }
        catch (IOException e) { return e.getMessage(); }
    }

    static String text(File game, String path) {
        try { return new String(Files.readAllBytes(new File(game, path).toPath())); } catch (IOException e) { throw new UncheckedIOException(e); }
    }

    static String fan(File games, String... files) throws IOException {
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        try (ZipOutputStream zip = new ZipOutputStream(bytes)) {
            for (int i = 0; i < files.length; i += 2) { zip.putNextEntry(new ZipEntry(files[i])); zip.write(files[i + 1].getBytes()); }
        }
        try { return FanFight.add(new ByteArrayInputStream(bytes.toByteArray()), games, f -> text(f.getParentFile(), f.getName()), null).id; } catch (IOException e) { return e.getMessage(); }
    }

    public static void main(String[] zips) throws IOException {
        File games = Files.createTempDirectory("fan").toFile();
        same(fan(games, "a/audiogroup1.dat", "one", "a/data.win", "17 Scampton_The_Great", "a/game.exe", "no", "../../x.ogg", "s"), "scampton");
        same(String.join(",", new java.util.TreeSet<>(java.util.Arrays.asList(new File(games, "fan/scampton").list()))), "audiogroup1.dat,data.win,x.ogg");
        same(fan(games, "c/index.html", "h", "c/index.pck", "p", "c/fight.txt", "cats\n", "c/evil.html", "e"), "cats");
        same(String.join(",", new java.util.TreeSet<>(java.util.Arrays.asList(new File(games, "fan/cats").list()))), "fight.txt,index.html,index.pck");
        same(fan(games, "fight.txt", "DISBELIEF"), "This is not one of the fights on this page (found: DISBELIEF).");
        same(fan(games, "a/data.win", "17 Other"), "This is not one of the fights on this page (found: 17 Other).");
        same(fan(games, "a/readme.txt", "x"), "There is no data.win in that zip.");
        same(text(games, "fan/scampton/data.win") + new File(games, "fan/new").exists(), "17 Scampton_The_Greatfalse");
        File game = new File(Files.createTempDirectory("zip").toFile(), "deltarune");
        for (String zip : zips) System.out.println(zip + ": " + add(game, new FileInputStream(zip)));
        if (zips.length > 0) { System.out.println(game); return; }
        same(place("data.win"), "data.win");
        same(place("DELTARUNE-for-Android/deltarune/data.win"), "data.win");
        same(place("A/B/Chapter6_Windows/lang/en.json"), "chapter6_windows/lang/en.json");
        same(place("DELTARUNE\\chapter12_windows\\DATA.WIN"), "chapter12_windows/data.win");
        same(place("x/mus/a.ogg"), "mus/a.ogg");
        for (String no : new String[] { "x/DELTARUNE.exe", "chapter1_windows/../../x", "__MACOSX/chapter1_windows/._data.win", "readme.txt", "chapter1_windows/" }) same(place(no), null);
        same(add(game, "g/deltarune/data.win", "Deltarune 1", "g/deltarune/chapter5_windows/data.win", "DELTARUNE Chapter 5", "../evil.txt", "x"), "2");
        same(add(game, "chapter6_windows/data.win", "DELTARUNE Chapter 6", "data.win", "Deltarune 2"), "2"); // a new chapter with its new chapter select
        same(text(game, "data.win") + text(game, "chapter5_windows/data.win"), "Deltarune 2DELTARUNE Chapter 5");
        same(add(game, "chapter6_windows/data.win", "").startsWith("Chapter 6 cannot be read"), true);
        same(add(game, "data.win", "UNDERTALE"), "The game's data.win is not from DELTARUNE (found: UNDERTALE).");
        same(text(game, "data.win") + text(game, "chapter6_windows/data.win"), "Deltarune 2DELTARUNE Chapter 6");
        same(new File(game, "chapter6_windows").list().length, 1); // no leftovers
        same(add(game, "photo.jpg", "x"), "There is no DELTARUNE in that file.");
        File other = new File(game.getParentFile(), "undertale");
        same(add(other, "Undertale/data.win", "16 UNDERTALE", "Undertale/mus_ruins.ogg", "x", "Undertale/UNDERTALE.exe", "x"), "2");
        same(add(other, "data.win", "17 UNDERTALE").contains("is not from UNDERTALE 1.08"), true);
        same(add(other, "data.win", "17 DELTARUNE").contains("is not from UNDERTALE 1.08"), true);
        same(text(other, "data.win") + text(other, "mus_ruins.ogg"), "16 UNDERTALEx");
        System.out.println("GameZip fine");
    }
}

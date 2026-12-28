package com.oliververnoum.undertaleport;

import java.io.*;
import java.util.*;
import java.util.regex.*;
import java.util.zip.*;

/** Takes a game, or some chapters of DELTARUNE, out of a zip. No Android in here: tests/GameZipTest.java runs on a computer. */
final class GameZip {
    interface Progress { void more(long bytes); }
    /** "16 UNDERTALE": the format and internal name of a data.win, "" if the engine cannot run it. */
    interface Probe { String name(File dataWin); }

    // Whatever folders are around it, and however many chapters there will be
    private static final Pattern INSIDE = Pattern.compile("(?:.*?/)?((?:chapter\\d+_windows|mus)/.+)", Pattern.CASE_INSENSITIVE);
    private static final Pattern TOP = Pattern.compile("(?:.*/)?(data\\.win|options\\.ini)", Pattern.CASE_INSENSITIVE);

    /** Where a file of the zip belongs in the game's folder; null: nowhere. */
    static String place(String name, boolean deltarune) {
        name = name.replace('\\', '/'); // as some Windows programs write it
        String file = name.substring(name.lastIndexOf('/') + 1), lower = file.toLowerCase(Locale.ROOT);
        if (file.isEmpty() || file.startsWith(".") || ("/" + name + "/").contains("/../") || lower.matches(".*\\.(exe|dll|pdb|zip|rar|7z)")) return null;
        if (!deltarune) return lower.matches("data\\.win|options\\.ini|credits\\.txt|splash\\.png") ? lower : lower.endsWith(".ogg") ? file : null; // all in one folder
        Matcher inside = INSIDE.matcher(name), top = TOP.matcher(name);
        if (inside.matches()) {
            String path = inside.group(1);
            int slash = path.indexOf('/');
            return path.substring(0, slash).toLowerCase(Locale.ROOT) + (path.indexOf('/', slash + 1) < 0 && lower.equals("data.win") ? "/data.win" : path.substring(slash));
        }
        return top.matches() ? lower : null;
    }

    /** Adds to what is there and replaces the same files. Returns how many came in. */
    static int add(InputStream from, File game, boolean deltarune, Probe probe, Progress progress) throws IOException { return add(from, game, deltarune, probe, progress, new ArrayList<>()); }

    /** `places` gets every file that came in, also when a later one fails. */
    static int add(InputStream from, File game, boolean deltarune, Probe probe, Progress progress, Collection<String> places) throws IOException {
        String root = game.getCanonicalPath() + File.separator;
        int count = 0;
        try (ZipInputStream zip = new ZipInputStream(new BufferedInputStream(from, 1 << 18))) {
            for (ZipEntry entry; (entry = zip.getNextEntry()) != null;) {
                String place = entry.isDirectory() ? null : place(entry.getName(), deltarune);
                if (place == null) continue;
                File file = new File(game, place), part = new File(file.getPath() + ".part");
                if (!file.getCanonicalPath().startsWith(root)) continue; // nothing outside of that folder
                file.getParentFile().mkdirs();
                try {
                    try (OutputStream out = new FileOutputStream(part)) { copy(zip, out, progress); }
                    if (place.endsWith("data.win")) check(place, probe.name(part), deltarune);
                    if (!part.renameTo(file)) throw new IOException("Could not write " + place);
                } finally {
                    part.delete(); // gone already if all went well
                }
                count++;
                places.add(place);
            }
        }
        if (count == 0) throw new IOException("There is no " + (deltarune ? "DELTARUNE" : "UNDERTALE") + " in that file.");
        return count;
    }

    private static void check(String place, String name, boolean deltarune) throws IOException {
        String what = place.startsWith("chapter") ? "Chapter " + place.replaceAll("\\D+", "") : "The game's data.win";
        if (name.isEmpty()) throw new IOException(what + " cannot be read. It is damaged, or it needs a newer version of this app. What was there before is still there.");
        if (deltarune ? !name.toUpperCase(Locale.ROOT).contains("DELTARUNE") : !name.equalsIgnoreCase("16 UNDERTALE"))
            throw new IOException(what + " is not from " + (deltarune ? "DELTARUNE" : "UNDERTALE 1.08") + " (found: " + name + ").");
    }

    static void copy(InputStream in, OutputStream out, Progress progress) throws IOException {
        byte[] block = new byte[1 << 18];
        for (int n; (n = in.read(block)) > 0;) {
            out.write(block, 0, n);
            if (progress != null) progress.more(n);
        }
    }
}

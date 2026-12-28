package com.oliververnoum.undertaleport;

import java.io.*;
import java.util.*;
import java.util.zip.*;

/** The fights made by fans, added with their creators' permission; the same list as FanFights.swift. The files are the player's own. No Android in here. */
final class FanFight {
    final String id, name, detail, internalName;

    private FanFight(String id, String name, String detail, String internalName) { this.id = id; this.name = name; this.detail = detail; this.internalName = internalName; }

    static final FanFight[] ALL = {
        new FanFight("disbelief", "Disbelief Papyrus", "UNDERTALE: Disbelief, by FlamesAtGames", "DISBELIEF"),
        new FanFight("scampton", "Scampton the Great", "DELTARUNE: Chapter Rewritten, by The Winterer and team", "Scampton_The_Great"),
    };

    File folder(File games) { return new File(games, "fan/" + id); }
    File data(File games) { return new File(folder(games), "data.win"); }

    /** What a fan game may bring, by its name without folders; programs never. */
    static String place(String name) {
        String file = name.substring(name.replace('\\', '/').lastIndexOf('/') + 1).toLowerCase(Locale.ROOT);
        return file.matches("data\\.win|options\\.ini|audiogroup\\d+\\.dat|[^.].*\\.ogg") ? file : null;
    }

    /** Which fight it is, its data.win says. What was there before stays until all of it is copied. */
    static FanFight add(InputStream from, File games, GameZip.Probe probe, GameZip.Progress progress) throws IOException {
        File part = new File(games, "fan/new");
        Store.delete(part);
        part.mkdirs();
        try {
            try (ZipInputStream zip = new ZipInputStream(new BufferedInputStream(from, 1 << 18))) {
                for (ZipEntry entry; (entry = zip.getNextEntry()) != null;) {
                    String place = entry.isDirectory() ? null : place(entry.getName());
                    if (place == null) continue;
                    File file = new File(part, place);
                    if (place.equals("data.win") && file.exists()) throw new IOException("There is more than one game in that zip.");
                    try (OutputStream out = new FileOutputStream(file)) { GameZip.copy(zip, out, progress); }
                }
            }
            File data = new File(part, "data.win");
            if (!data.isFile()) throw new IOException("There is no data.win in that zip.");
            String found = probe.name(data);
            for (FanFight fight : ALL) {
                if (!found.endsWith(" " + fight.internalName)) continue;
                Store.delete(fight.folder(games));
                if (!part.renameTo(fight.folder(games))) throw new IOException("Could not write " + fight.name);
                return fight;
            }
            throw new IOException(found.isEmpty() ? "The data.win in it cannot be read by this app." : "This is not one of the fights on this page (found: " + found + ").");
        } finally { Store.delete(part); }
    }
}

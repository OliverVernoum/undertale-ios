package com.oliververnoum.undertaleport;

import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.text.SimpleDateFormat;
import java.util.*;
import java.util.zip.*;
import org.json.*;

/** The save folder of one game, its backups, and what the saves say (SaveSummary.swift). */
final class Saves {
    private final boolean deltarune;
    private final File files, folder, backups;
    private final JSONArray areas;

    Saves(File files, boolean deltarune, JSONObject areas) {
        this.files = files;
        this.deltarune = deltarune;
        this.areas = areas.optJSONArray(deltarune ? "deltarune" : "undertale");
        String more = deltarune ? " DELTARUNE" : "";
        folder = new File(files, "Saves" + more);
        backups = new File(files, "Save Backups" + more);
    }

    File folder() {
        File old = new File(files, folder.getName() + ".old");
        if (!folder.isDirectory() && old.isDirectory()) old.renameTo(folder); // the app was stopped in the middle of putBack
        folder.mkdirs();
        return folder;
    }

    List<File> list() {
        File[] found = folder().listFiles(File::isFile);
        List<File> list = new ArrayList<>(found == null ? Collections.<File>emptyList() : Arrays.asList(found));
        Collections.sort(list);
        return list;
    }

    // ===[ Backups ]===

    /** Newest first. */
    List<File> backups() {
        File early = new File(files, "Backup of " + folder.getName() + ".zip"); // where version 0.13 had its only one
        if (early.isFile()) { backups.mkdirs(); early.renameTo(new File(backups, "2026-12-24 first.zip")); }
        File[] found = backups.listFiles((dir, name) -> name.endsWith(".zip"));
        List<File> list = new ArrayList<>(found == null ? Collections.<File>emptyList() : Arrays.asList(found));
        Collections.sort(list, Collections.reverseOrder());
        return list;
    }

    private void backUp() throws IOException {
        if (list().isEmpty()) return;
        backups.mkdirs();
        File file = new File(backups, new SimpleDateFormat("yyyy-MM-dd HH-mm-ss-SSS", Locale.ROOT).format(new Date()) + ".zip"), part = new File(file.getPath() + ".part");
        try (OutputStream out = new FileOutputStream(part)) { pack(out); }
        if (!part.renameTo(file)) throw new IOException("Could not write the backup. Nothing was changed.");
    }

    void pack(OutputStream to) throws IOException {
        try (ZipOutputStream zip = new ZipOutputStream(to)) {
            for (File file : list()) {
                ZipEntry entry = new ZipEntry(file.getName());
                entry.setTime(file.lastModified());
                zip.putNextEntry(entry);
                try (InputStream in = new FileInputStream(file)) { GameZip.copy(in, zip, null); }
                zip.closeEntry();
            }
        }
    }

    /** Makes the saves exactly those of the backup. */
    void putBack(File backup) throws IOException {
        HashMap<String, byte[]> found = new HashMap<>();
        try (InputStream in = new FileInputStream(backup)) { take(backup.getName(), in, found); }
        if (found.isEmpty()) throw new IOException("That backup is empty. Nothing was changed.");
        backUp();
        File staged = new File(files, folder.getName() + ".new"), old = new File(files, folder.getName() + ".old");
        Store.delete(staged);
        Store.delete(old);
        staged.mkdirs();
        for (Map.Entry<String, byte[]> save : found.entrySet()) try (OutputStream out = new FileOutputStream(new File(staged, save.getKey()))) { out.write(save.getValue()); }
        if (!folder().renameTo(old) || !staged.renameTo(folder)) { folder(); throw new IOException("Could not put the backup in place. Your saves are as they were."); }
        Store.delete(old);
    }

    // ===[ Bringing saves in ]===

    private boolean isSave(String name) {
        if (!deltarune) return name.matches("file\\d+|undertale\\.ini|config\\.ini|system_information_\\d+|extras_\\w+\\.ini");
        return name.matches("filech\\d+_\\d+|dr\\.ini|true_config\\.ini|(keyconfig|config)_\\d+\\.ini");
    }

    private static byte[] small(InputStream in, String name) throws IOException {
        byte[] bytes = new byte[1 << 20];
        int length = 0;
        for (int n; length < bytes.length && (n = in.read(bytes, length, bytes.length - length)) > 0;) length += n;
        if (length == bytes.length) throw new IOException(name + " is too large for a save.");
        return Arrays.copyOf(bytes, length);
    }

    /** A save file, or a zip with some. Without the folders of a zip, so nothing can land beside the saves. */
    void take(String name, InputStream from, Map<String, byte[]> found) throws IOException {
        name = name.toLowerCase(Locale.ROOT); // PC file names have no case; the games ask for lower case
        if (!name.endsWith(".zip")) {
            if (isSave(name)) found.put(name, small(from, name));
            return;
        }
        ZipInputStream zip = new ZipInputStream(from);
        for (ZipEntry entry; (entry = zip.getNextEntry()) != null;) {
            String inside = entry.getName().replace('\\', '/').toLowerCase(Locale.ROOT);
            inside = inside.substring(inside.lastIndexOf('/') + 1);
            if (!entry.isDirectory() && isSave(inside)) found.put(inside, small(zip, inside));
        }
    }

    /** Replaces those of the same name, after a backup. */
    void add(Map<String, byte[]> found) throws IOException { add(found, true); }

    void add(Map<String, byte[]> found, boolean keepOld) throws IOException {
        if (found.isEmpty()) throw new IOException("No save files of this game found. Nothing was changed.");
        if (keepOld) backUp();
        for (Map.Entry<String, byte[]> save : found.entrySet()) {
            File part = new File(files, "save.part");
            try (OutputStream out = new FileOutputStream(part)) { out.write(save.getValue()); }
            if (!part.renameTo(new File(folder(), save.getKey()))) throw new IOException("Could not write " + save.getKey());
        }
    }

    // ===[ What they say: { title, name, level, time, place, route }, "" = none ]===

    List<String[]> summaries() { return summaries(this::lines); }

    /** The one that was played last, or null. `from`: a backup, null = the saves. */
    String[] newest(File from) {
        String[] newest = null;
        long time = Long.MIN_VALUE;
        Map<String, byte[]> files = new HashMap<>();
        Map<String, Long> times = new HashMap<>();
        if (from != null) try (ZipFile zip = new ZipFile(from)) {
            for (Enumeration<? extends ZipEntry> all = zip.entries(); all.hasMoreElements();) {
                ZipEntry entry = all.nextElement();
                if (entry.getName().startsWith("file")) try (InputStream in = zip.getInputStream(entry)) { files.put(entry.getName(), small(in, entry.getName())); times.put(entry.getName(), entry.getTime()); }
            }
        } catch (IOException e) { return null; }
        java.util.function.Function<String, String[]> lines = from == null ? this::lines : name -> files.containsKey(name) ? split(files.get(name)) : new String[0];
        if (!deltarune) return undertale(lines.apply("file0"));
        for (int chapter = 1; chapter <= 7; chapter++) for (int slot = 0; slot < 3; slot++) {
            String name = "filech" + chapter + "_" + slot;
            String[] one = deltarune(lines.apply(name), chapter, slot, new String[0]);
            long at = from == null ? new File(folder(), name).lastModified() : times.containsKey(name) ? times.get(name) : 0;
            if (one != null && at > time) { newest = one; time = at; }
        }
        return newest;
    }

    /** "Chapter 2, Cyber City", "Waterfall". */
    static String whereabouts(String[] save) {
        String chapter = save[0].startsWith("Chapter") ? save[0].split(",")[0] : "";
        return chapter + (chapter.isEmpty() || save[4].isEmpty() ? "" : ", ") + save[4];
    }

    /** "Today 23:40", "Yesterday 23:40", "12 Dec 23:40". */
    static String moment(long time, long now, TimeZone zone) {
        long day = Math.floorDiv(time + zone.getOffset(time), 86400000L), days = Math.floorDiv(now + zone.getOffset(now), 86400000L) - day;
        SimpleDateFormat clock = new SimpleDateFormat("HH:mm", Locale.ENGLISH), date = new SimpleDateFormat("d MMM", Locale.ENGLISH), year = new SimpleDateFormat("yyyy", Locale.ENGLISH);
        for (SimpleDateFormat format : new SimpleDateFormat[] { clock, date, year }) format.setTimeZone(zone);
        String then = year.format(new Date(time));
        return (days == 0 ? "Today" : days == 1 ? "Yesterday" : date.format(new Date(time)) + (then.equals(year.format(new Date(now))) ? "" : " " + then)) + " " + clock.format(new Date(time));
    }

    /** By when it was made. */
    static String title(File backup) {
        String name = backup.getName().replace(".zip", "");
        try { return moment(new SimpleDateFormat("yyyy-MM-dd HH-mm-ss-SSS", Locale.ROOT).parse(name).getTime(), System.currentTimeMillis(), TimeZone.getDefault()); } catch (java.text.ParseException e) { return name; }
    }

    private List<String[]> summaries(java.util.function.Function<String, String[]> lines) {
        List<String[]> list = new ArrayList<>();
        if (!deltarune) { String[] one = undertale(lines.apply("file0")); if (one != null) list.add(one); return list; }
        String[] settings = lines.apply("dr.ini");
        for (int chapter = 1; chapter <= 7; chapter++) for (int slot = 0; slot < 6; slot++) {
            String[] one = deltarune(lines.apply("filech" + chapter + "_" + slot), chapter, slot, settings);
            if (one != null) list.add(one);
        }
        return list;
    }

    private static String[] split(byte[] file) { return new String(file, StandardCharsets.UTF_8).split("\r\n|\n|\r", -1); }

    private String[] lines(String name) {
        File file = new File(folder(), name);
        if (!file.isFile() || file.length() > 1_000_000) return new String[0];
        try { return split(Files.readAllBytes(file.toPath())); } catch (IOException e) { return new String[0]; }
    }

    /** Numbers come as "20", "20.00" or with a space behind them. -1 = none. */
    private static int number(String line) {
        try { return (int) Double.parseDouble(line.trim()); } catch (NumberFormatException e) { return -1; }
    }

    private String place(int room) {
        for (int i = 0; i < areas.length(); i++) if (room >= areas.optJSONArray(i).optInt(0) && room <= areas.optJSONArray(i).optInt(1)) return areas.optJSONArray(i).optString(2);
        return null;
    }

    /** The time as the games' own save box has it. */
    private static String[] summary(String title, String name, int level, int frames, String place, String route) {
        int seconds = frames / 30;
        return new String[] { title, name, "LV " + level, seconds / 60 + ":" + (seconds % 60 < 10 ? "0" : "") + seconds % 60, place == null ? "" : place, route == null ? "" : route };
    }

    private String[] undertale(String[] l) {
        if (l.length < 549) return null;
        int level = number(l[1]), kills = number(l[11]), room = number(l[547]), time = number(l[548]);
        if (level < 0 || kills < 0 || room < 0 || time < 0) return null;
        java.util.function.IntUnaryOperator flag = i -> number(l[30 + i]);
        String place = place(room);
        // The game's own list of what a genocide run has done, in order; how far it must be in each area.
        boolean[] steps = { flag.applyAsInt(202) >= 20, flag.applyAsInt(45) == 4, flag.applyAsInt(52) == 1, flag.applyAsInt(53) == 1, flag.applyAsInt(54) == 1, flag.applyAsInt(57) == 2,
            flag.applyAsInt(203) >= 16, flag.applyAsInt(67) == 1, flag.applyAsInt(81) == 1, flag.applyAsInt(252) == 1, flag.applyAsInt(204) >= 18,
            flag.applyAsInt(251) == 1 && flag.applyAsInt(350) == 1, flag.applyAsInt(402) == 1, flag.applyAsInt(397) == 1, flag.applyAsInt(205) >= 40, flag.applyAsInt(425) == 1 };
        int done = 0, needed = 17;
        while (flag.applyAsInt(26) == 0 && done < steps.length && steps[done]) done++;
        String[] places = { "Ruins", "Snowdin", "Waterfall", "Hotland", "CORE", "New Home" };
        for (int i = 0; i < places.length; i++) if (places[i].equals(place)) needed = new int[] { 1, 2, 7, 12, 12, 16 }[i];
        return summary("Save", l[0], level, time, place, done >= needed ? "Genocide so far" : kills == 0 ? "No kills" : kills + (kills == 1 ? " kill" : " kills"));
    }

    private String[] deltarune(String[] l, int chapter, int slot, String[] settings) {
        int count = l.length;
        while (count > 0 && l[count - 1].trim().isEmpty()) count--;
        if (count <= 100) return null;
        int level = number(l[12]), room = number(l[count - 2]), time = number(l[count - 1]);
        if (level < 0 || room < 0 || time < 0) return null;
        boolean finished = slot > 2, here = false, sideB = false; // 3...5 are the slots as they were when the chapter was finished
        for (String line : settings) {
            if (line.startsWith("[")) here = line.equals("[G_" + chapter + "_" + slot + "]");
            if (here && line.startsWith("SideB=")) sideB = number(line.substring(6).replace("\"", "")) > 0;
        }
        return summary("Chapter " + chapter + ", slot " + (slot % 3 + 1) + (finished ? ", finished" : ""),
            l[0], level, time, finished ? null : place(room), sideB ? "Weird route" : null);
    }
}

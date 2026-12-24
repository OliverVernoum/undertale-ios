package com.oliververnoum.undertaleport;

import android.content.Context;
import android.content.SharedPreferences;
import android.content.res.AssetManager;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import java.util.zip.*;
import org.json.*;

/** Settings, game files, saves, achievements and records. */
final class Store {
    final Context context;
    final SharedPreferences prefs;
    final JSONArray awards, wardrobe;

    Store(Context context) {
        this.context = context;
        prefs = context.getSharedPreferences("settings", Context.MODE_PRIVATE);
        try {
            awards = new JSONArray(asset("awards.json"));
            wardrobe = new JSONArray(asset("wardrobe.json"));
        } catch (JSONException e) {
            throw new IllegalStateException(e); // built into the app
        }
    }

    // ===[ Settings ]===

    boolean on(String key) { return on(key, false); }
    boolean on(String key, boolean otherwise) { return prefs.getBoolean(key, otherwise); }
    int number(String key, int otherwise) { return prefs.getInt(key, otherwise); }
    void set(String key, boolean value) { prefs.edit().putBoolean(key, value).apply(); }
    void set(String key, int value) { prefs.edit().putInt(key, value).apply(); }
    void set(String key, String value) { prefs.edit().putString(key, value).apply(); }
    float volume(String key) { return number(key, 100) / 100f; }

    // ===[ Files ]===

    String asset(String name) {
        try (InputStream in = context.getAssets().open(name)) {
            return new String(read(in), StandardCharsets.UTF_8);
        } catch (IOException e) {
            return "";
        }
    }

    static byte[] read(InputStream in) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        copy(in, out, null);
        return out.toByteArray();
    }

    interface Progress { void more(long bytes); }

    static void copy(InputStream in, OutputStream out, Progress progress) throws IOException {
        byte[] block = new byte[1 << 18];
        for (int n; (n = in.read(block)) > 0;) {
            out.write(block, 0, n);
            if (progress != null) progress.more(n);
        }
    }

    File games() { return new File(context.getFilesDir(), "data"); }
    File folder(boolean deltarune) { return new File(games(), deltarune ? "deltarune" : "undertale"); }
    File data(boolean deltarune) { return new File(folder(deltarune), "data.win"); }
    boolean has(boolean deltarune) { return data(deltarune).isFile(); }

    String chapters() {
        StringBuilder list = new StringBuilder();
        for (int i = 1; i <= 9; i++) if (new File(folder(true), "chapter" + i + "_windows/data.win").isFile()) list.append(list.length() > 0 ? ", " : "").append(i);
        return list.length() == 0 ? "none" : list.toString();
    }

    File saves(boolean deltarune) {
        File folder = new File(context.getFilesDir(), deltarune ? "Saves DELTARUNE" : "Saves");
        folder.mkdirs();
        return folder;
    }

    File scratch() {
        File folder = new File(context.getCacheDir(), "Dojo");
        delete(folder);
        folder.mkdirs();
        return folder;
    }

    static void delete(File file) {
        File[] inside = file.listFiles();
        if (inside != null) for (File f : inside) delete(f);
        file.delete();
    }

    /** What the app brings and the phone does not have yet: line of files.txt to size. The engine needs real files. */
    LinkedHashMap<String, Long> missing() {
        LinkedHashMap<String, Long> list = new LinkedHashMap<>();
        for (String line : asset("files.txt").split("\n")) { // "size crc path"
            String[] parts = line.split(" ", 3);
            if (parts.length < 3) continue;
            long size = Long.parseLong(parts[0]);
            File file = new File(games(), parts[2]);
            if (file.length() != size || !parts[1].equals(prefs.getString("crc." + parts[2], ""))) list.put(line, size);
        }
        return list;
    }

    void unpack(Map<String, Long> list, Progress progress) throws IOException {
        AssetManager assets = context.getAssets();
        for (String line : list.keySet()) {
            String[] parts = line.split(" ", 3);
            String path = parts[2];
            File file = new File(games(), path), part = new File(file.getPath() + ".part");
            file.getParentFile().mkdirs();
            try (InputStream in = assets.open("data/" + path, AssetManager.ACCESS_STREAMING); OutputStream out = new FileOutputStream(part)) {
                copy(in, out, progress);
            }
            if (!part.renameTo(file)) throw new IOException("Could not write " + path);
            set("crc." + path, parts[1]);
        }
    }

    /** Game files from a zip with the folder "deltarune" in it; it may be one of several. Returns how many came in. */
    int addGame(InputStream from, Progress progress) throws IOException {
        String root = folder(true).getCanonicalPath() + File.separator;
        int count = 0;
        try (ZipInputStream zip = new ZipInputStream(new BufferedInputStream(from, 1 << 18))) {
            for (ZipEntry entry; (entry = zip.getNextEntry()) != null;) {
                File file = new File(games(), entry.getName());
                if (entry.isDirectory() || !file.getCanonicalPath().startsWith(root)) continue; // nothing outside of that folder
                File part = new File(file.getPath() + ".part");
                file.getParentFile().mkdirs();
                try (OutputStream out = new FileOutputStream(part)) {
                    copy(zip, out, progress);
                } catch (IOException e) {
                    part.delete();
                    throw e;
                }
                if (!part.renameTo(file)) throw new IOException("Could not write " + entry.getName());
                count++;
            }
        }
        if (count == 0) throw new IOException("There is no DELTARUNE in that file.");
        return count;
    }

    // ===[ Saves as one zip ]===

    void exportSaves(boolean deltarune, OutputStream to) throws IOException {
        try (ZipOutputStream zip = new ZipOutputStream(to)) {
            File[] files = saves(deltarune).listFiles();
            if (files != null) for (File file : files) {
                if (!file.isFile()) continue;
                zip.putNextEntry(new ZipEntry(file.getName()));
                try (InputStream in = new FileInputStream(file)) { copy(in, zip, null); }
                zip.closeEntry();
            }
        }
    }

    private static boolean isSave(boolean deltarune, String name) {
        String n = name.toLowerCase(Locale.ROOT);
        if (!deltarune) return n.matches("file\\d+|undertale\\.ini|config\\.ini|system_information_\\d+");
        return n.matches("filech\\d+_\\d+|dr\\.ini|true_config\\.ini|(keyconfig|config)_\\d+\\.ini");
    }

    /** All or nothing, and the ones from before are kept as a backup. Returns how many came in. */
    int importSaves(boolean deltarune, InputStream from) throws IOException {
        HashMap<String, byte[]> found = new HashMap<>();
        try (ZipInputStream zip = new ZipInputStream(from)) {
            for (ZipEntry entry; (entry = zip.getNextEntry()) != null;) {
                String name = new File(entry.getName()).getName(); // no folders, so nothing can leave the saves
                if (entry.isDirectory() || !isSave(deltarune, name)) continue;
                byte[] bytes = new byte[1 << 20];
                int length = 0;
                for (int n; length < bytes.length && (n = zip.read(bytes, length, bytes.length - length)) > 0;) length += n;
                if (length == bytes.length) throw new IOException(name + " is too large for a save.");
                found.put(deltarune ? name : name.toLowerCase(Locale.ROOT), Arrays.copyOf(bytes, length));
            }
        }
        if (found.isEmpty()) throw new IOException("There are no saves of this game in that file.");
        File now = saves(deltarune), backup = new File(context.getFilesDir(), "Backup of " + now.getName() + ".zip");
        String[] before = now.list();
        if (before != null && before.length > 0) try (OutputStream out = new FileOutputStream(backup)) { exportSaves(deltarune, out); }
        for (Map.Entry<String, byte[]> save : found.entrySet()) {
            File part = new File(now, save.getKey() + ".part");
            try (OutputStream out = new FileOutputStream(part)) { out.write(save.getValue()); }
            if (!part.renameTo(new File(now, save.getKey()))) throw new IOException("Could not write " + save.getKey());
        }
        return found.size();
    }

    // ===[ Achievements ]===

    private JSONObject json(String key) {
        try { return new JSONObject(prefs.getString(key, "{}")); } catch (JSONException e) { return new JSONObject(); }
    }

    /** When it was earned, 0 = not yet. */
    long earned(String award) { return json("awards.unlocked").optLong(award); }

    /** Returns the titles of those that are new. */
    synchronized List<String> unlock(Collection<String> ids) {
        JSONObject known = json("awards.unlocked");
        List<String> new_ = new ArrayList<>();
        try {
            for (int i = 0; i < awards.length(); i++) {
                JSONObject award = awards.getJSONObject(i);
                String id = award.getString("id");
                if (!ids.contains(id) || known.has(id)) continue;
                known.put(id, System.currentTimeMillis());
                new_.add(award.getString("title"));
            }
        } catch (JSONException e) { throw new IllegalStateException(e); }
        if (!new_.isEmpty()) set("awards.unlocked", known.toString());
        return new_;
    }

    /** For Engine.awards. */
    String watched(boolean deltarune) {
        StringBuilder list = new StringBuilder();
        for (int i = 0; i < awards.length(); i++) {
            JSONObject award = awards.optJSONObject(i);
            if (isOf(award, deltarune) && award.has("when") && earned(award.optString("id")) == 0)
                list.append(award.optString("id")).append(' ').append(award.optString("when")).append('\n');
        }
        return list.toString();
    }

    static boolean isOf(JSONObject award, boolean deltarune) { return award.optString("game").equals(deltarune ? "deltarune" : "undertale"); }

    /** Those of the dojo, from its records: "undertale|Snowdin: Papyrus|LV 1", "undertale|Main boss rush|LV 1|heal". */
    List<String> checkDojo() {
        JSONObject records = json("dojo.records");
        List<String> ids = new ArrayList<>();
        for (int i = 0; i < awards.length(); i++) {
            JSONObject award = awards.optJSONObject(i);
            HashSet<String> won = new HashSet<>();
            boolean earned = false;
            for (Iterator<String> keys = records.keys(); keys.hasNext();) {
                String key = keys.next();
                JSONObject record = records.optJSONObject(key);
                String[] parts = key.split("\\|");
                if (!parts[0].equals(award.optString("game")) || record.optInt("wins") == 0) continue;
                won.add(parts[1]);
                String dojo = award.optString("dojo");
                if (!dojo.isEmpty() && (parts[1].equals(dojo) || parts[1].endsWith(": " + dojo)) && (!award.optBoolean("noHit") || record.optBoolean("noHit"))) earned = true;
            }
            if (earned || award.has("wins") && won.size() >= award.optInt("wins")) ids.add(award.optString("id"));
        }
        return unlock(ids);
    }

    // ===[ Records of the dojo ]===

    static String time(double seconds) {
        long tenths = Math.round(seconds * 10);
        return String.format(Locale.ROOT, "%d:%02d.%d", tenths / 600, tenths / 10 % 60, tenths % 10);
    }

    String record(String title) {
        JSONObject r = json("dojo.records").optJSONObject(title);
        if (r == null || !r.has("best")) return null;
        int streak = r.optInt("streak"), longest = r.optInt("longest");
        return time(r.optDouble("best")) + (r.optBoolean("noHit") ? ", no hits" : "") + (streak > 1 ? ", streak " + streak : "")
            + (longest > Math.max(streak, 1) ? ", longest " + longest : "");
    }

    /** `title` is null for what is not recorded. Returns what to tell the player, or null. */
    String finish(int won, int of, double seconds, int hits, String title, boolean practice) {
        ArrayList<String> lines = new ArrayList<>();
        boolean complete = of > 0 && won == of;
        if (complete) {
            lines.add(of == 1 ? "You won!" : "You won all " + of + " fights!");
            lines.add("Time " + time(seconds));
            if (hits == 0 && !practice) lines.add("No hits taken!");
        } else if (of > 1) lines.add("You won " + won + " of " + of + " fights.");
        if (practice) {
            if (complete) lines.add("Practice is not recorded.");
        } else if (title != null) try {
            JSONObject all = json("dojo.records"), r = all.optJSONObject(title);
            if (r == null) r = new JSONObject();
            if (complete) {
                double best = r.optDouble("best", Double.MAX_VALUE);
                if (r.has("best")) lines.add(seconds < best ? "New best! Before: " + time(best) : "Best: " + time(best));
                int streak = r.optInt("streak") + 1;
                r.put("best", Math.min(best, seconds)).put("noHit", r.optBoolean("noHit") || hits == 0).put("wins", r.optInt("wins") + 1)
                    .put("streak", streak).put("longest", Math.max(streak, r.optInt("longest")));
                if (streak > 1) lines.add(streak + " wins in a row");
            } else r.put("streak", 0);
            set("dojo.records", all.put(title, r).toString());
        } catch (JSONException e) { throw new IllegalStateException(e); }
        return lines.isEmpty() ? null : String.join("\n", lines);
    }

    // ===[ Wardrobe ]===

    List<JSONObject> cosmetics(String kind) {
        List<JSONObject> list = new ArrayList<>();
        for (int i = 0; i < wardrobe.length(); i++) if (wardrobe.optJSONObject(i).optString("kind").equals(kind)) list.add(wardrobe.optJSONObject(i));
        return list;
    }

    JSONObject worn(String kind) {
        List<JSONObject> list = cosmetics(kind);
        String id = prefs.getString("wardrobe." + kind, "");
        for (JSONObject item : list) if (item.optString("id").equals(id)) return item;
        return list.get(0);
    }

    /** For Engine.options: 0xRRGGBB, 0 = the game's own, -1 = all in turn. */
    int soul() {
        String value = worn("soul").optString("value");
        return value.isEmpty() ? 0 : value.equals("rainbow") ? -1 : Integer.parseInt(value, 16);
    }
}

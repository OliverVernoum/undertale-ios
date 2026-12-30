package com.oliververnoum.undertaleport;

import android.content.Context;
import android.content.SharedPreferences;
import android.content.res.AssetManager;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import org.json.*;

/** Settings, game files, saves, achievements and records. */
final class Store {
    final Context context;
    final SharedPreferences prefs;
    final JSONArray awards, wardrobe, lines;
    final JSONObject hosts;
    final JSONArray walkers, duets, moods;
    private final JSONObject phone;
    private final Saves savesOfUndertale, savesOfDeltarune;

    Store(Context context) {
        this.context = context;
        prefs = context.getSharedPreferences("settings", Context.MODE_PRIVATE);
        try {
            awards = new JSONArray(asset("awards.json"));
            wardrobe = new JSONArray(asset("wardrobe.json"));
            lines = new JSONArray(asset("lines.json"));
            hosts = new JSONObject(asset("hosts.json"));
            walkers = new JSONArray(asset("walkers.json"));
            duets = new JSONArray(asset("duets.json"));
            moods = new JSONArray(asset("moods.json"));
            phone = new JSONObject(asset("phone.json"));
            JSONObject areas = new JSONObject(asset("areas.json"));
            savesOfUndertale = new Saves(context.getFilesDir(), false, areas);
            savesOfDeltarune = new Saves(context.getFilesDir(), true, areas);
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

    /** 0 D-pad, 1 joystick, 2 joystick that starts under the thumb. Before version 0.14 it was a switch, as was the look. */
    int movement() { return number("controls.style", on("controls.stick", true) ? 1 : 0); }
    /** The wall in portrait: 0 by area, 1...7 one area, -1 none. */
    int wall() { return number("controls.look", on("controls.handheld", true) ? 0 : -1); }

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
        GameZip.copy(in, out, null);
        return out.toByteArray();
    }

    File games() { return new File(context.getFilesDir(), "data"); }
    File folder(boolean deltarune) { return new File(games(), deltarune ? "deltarune" : "undertale"); }
    File data(boolean deltarune) { return new File(folder(deltarune), "data.win"); }
    boolean has(boolean deltarune) { return data(deltarune).isFile(); }

    File fanSaves(FanFight fight) {
        File folder = new File(context.getFilesDir(), "Saves " + fight.name);
        folder.mkdirs();
        return folder;
    }

    FanFight addFan(InputStream zip, GameZip.Progress more) throws IOException {
        FanFight fight = FanFight.add(zip, games(), part -> Engine.probe(part.getPath()), more);
        for (File file : fight.folder(games()).listFiles()) set("own.fan/" + fight.id + "/" + file.getName(), true);
        return fight;
    }

    /** From a zip of the player's. The app's own copies do not come back over these. */
    void addGame(InputStream zip, boolean deltarune, GameZip.Progress more) throws IOException {
        List<String> places = new ArrayList<>();
        try { GameZip.add(zip, folder(deltarune), deltarune, part -> Engine.probe(part.getPath()), more, places); }
        finally { for (String place : places) set("own." + (deltarune ? "deltarune/" : "undertale/") + place, true); }
    }

    String chapters() {
        StringBuilder list = new StringBuilder();
        for (int i = 1; i <= 99; i++) if (new File(folder(true), "chapter" + i + "_windows/data.win").isFile()) list.append(list.length() > 0 ? ", " : "").append(i);
        return list.length() == 0 ? "none" : list.toString();
    }

    Saves saves(boolean deltarune) { return deltarune ? savesOfDeltarune : savesOfUndertale; }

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
            if (on("own." + parts[2])) continue;
            if (file.length() != size || !parts[1].equals(prefs.getString("crc." + parts[2], ""))) list.put(line, size);
        }
        return list;
    }

    void unpack(Map<String, Long> list, GameZip.Progress progress) throws IOException {
        AssetManager assets = context.getAssets();
        for (String line : list.keySet()) {
            String[] parts = line.split(" ", 3);
            String path = parts[2];
            File file = new File(games(), path), part = new File(file.getPath() + ".part");
            file.getParentFile().mkdirs();
            try (InputStream in = assets.open("data/" + path, AssetManager.ACCESS_STREAMING); OutputStream out = new FileOutputStream(part)) {
                GameZip.copy(in, out, progress);
            }
            if (!part.renameTo(file)) throw new IOException("Could not write " + path);
            set("crc." + path, parts[1]);
        }
    }

    // ===[ Mod files ]===

    /** As in Mod.swift: the coloured sprites, Mad Mew Mew, the borders, her picture. */
    static final String[] MODS = { "colour_mod.win", "mewmew.pck", "border_mod.win", "mewmew_skin.png" };

    boolean hasMod(int kind) { return new File(folder(false), MODS[kind]).isFile(); }

    private void enable(int kind) {
        if (kind == 0) set("extras.coloredSprites", true);
        if (kind == 1) set("extras.consoleContent", true); // her door is in it
        if (kind == 2 && number("extras.border", 0) == 0) set("extras.border", 3);
    }

    /** Mods that came with the app are on the first time; later choices win. */
    void enableOwnMods() {
        String files = asset("files.txt");
        for (int kind = 0; kind < MODS.length; kind++) {
            if (!files.contains(" undertale/" + MODS[kind] + "\n") || on("mods.default." + MODS[kind])) continue;
            enable(kind);
            set("mods.default." + MODS[kind], true);
        }
    }

    void addMod(int kind, InputStream from, GameZip.Progress more) throws IOException {
        File file = new File(folder(false), MODS[kind]), part = new File(file.getPath() + ".part");
        try {
            try (OutputStream out = new FileOutputStream(part)) { GameZip.copy(from, out, more); }
            boolean good = kind == 3 ? android.graphics.BitmapFactory.decodeFile(part.getPath()) != null : Engine.probeMod(kind, part.getPath(), data(false).getPath()) > 0;
            if (!good) throw new IOException("This is not a file that works here.");
            if (!part.renameTo(file)) throw new IOException("Could not write " + MODS[kind]);
            set("own.undertale/" + MODS[kind], true); // the app's own copy does not come back over it
            if (kind != 1) enable(kind);
        } finally { part.delete(); }
    }

    void removeMod(int kind) {
        new File(folder(false), MODS[kind]).delete();
        set("own.undertale/" + MODS[kind], true);
    }

    // ===[ Challenge of the day ]===

    static int today() { return Challenge.day(Calendar.getInstance()); }

    JSONObject challenges(boolean deltarune) { return json(deltarune ? "challenge.deltarune" : "challenge.undertale"); }

    void winChallenge(int day, boolean deltarune) {
        JSONObject log = challenges(deltarune);
        if (day <= log.optInt("last")) return;
        try {
            log.put("streak", log.optInt("last") == day - 1 ? log.optInt("streak") + 1 : 1).put("total", log.optInt("total") + 1).put("last", day);
        } catch (JSONException e) { throw new IllegalStateException(e); }
        set(deltarune ? "challenge.deltarune" : "challenge.undertale", log.toString());
    }

    String challengeSummary(int today, boolean deltarune) {
        JSONObject log = challenges(deltarune);
        int days = log.optInt("last") >= today - 1 ? log.optInt("streak") : 0;
        return (log.optInt("last") == today ? "Done today. " : "") + log.optInt("total") + " won" + (days > 1 ? ", " + days + " days in a row" : "");
    }

    // ===[ The phone ]===

    /** What is heard. `three` is told when it makes three that answered. */
    JSONObject call(String number, Runnable three) {
        JSONObject call = phone.optJSONObject(number);
        if (call == null) try { return new JSONObject("{\"text\": \"* It rings for a long time.\\n* Nobody picks up.\", \"sounds\": [\"0 snd_phone\"], \"songs\": []}"); } catch (JSONException e) { throw new IllegalStateException(e); }
        JSONObject known = json("phone.answered");
        try { known.put(number, true); } catch (JSONException e) { throw new IllegalStateException(e); }
        set("phone.answered", known.toString());
        if (known.length() >= 3) three.run();
        return call;
    }

    // ===[ Achievements ]===

    JSONObject json(String key) {
        try { return new JSONObject(prefs.getString(key, "{}")); } catch (JSONException e) { return new JSONObject(); }
    }

    /** When; 0 = not yet. "a|b": the first of them. */
    long earned(String award) {
        long first = 0;
        for (String one : award.split("\\|")) { long time = json("awards.unlocked").optLong(one); if (time != 0 && (first == 0 || time < first)) first = time; }
        return first;
    }

    boolean owns(JSONObject item) { return item.isNull("award") || earned(item.optString("award")) != 0 || json("wardrobe.given").has(item.optString("code")); }

    private String trail = "";

    /** Workshop in Wardrobe.swift. Null = a call like any other. */
    String workshop(String number, String secret) {
        trail = (trail + number).substring(Math.max(0, trail.length() + number.length() - 12));
        if (!on("workshop")) {
            if (trail.length() < 12 || !scrambled(trail).equals(secret)) return null;
            set("workshop", true);
            return "* (Click.)\n* The workshop is open. What is locked in the wardrobe shows its number there: call it.\n* 8000 gives everything. 8999 takes it all back and closes the workshop.";
        }
        if (number.equals("8999")) {
            set("wardrobe.given", "{}");
            set("workshop", false);
            return "* (Click.)\n* The workshop is closed.";
        }
        String got = null;
        JSONObject given = json("wardrobe.given");
        for (int i = 0; i < wardrobe.length(); i++) {
            JSONObject item = wardrobe.optJSONObject(i);
            if (!number.equals("8000") && !number.equals(item.optString("code"))) continue;
            try { given.put(item.optString("code"), true); } catch (JSONException e) { throw new IllegalStateException(e); }
            got = "* (Click.)\n* " + (number.equals("8000") ? "Everything in the wardrobe" : item.optString("name")) + " is yours.";
        }
        if (got != null) set("wardrobe.given", given.toString());
        return got;
    }

    static String scrambled(String digits) {
        try {
            java.security.MessageDigest sha = java.security.MessageDigest.getInstance("SHA-256");
            byte[] data = digits.getBytes(StandardCharsets.UTF_8);
            for (int i = 0; i < 5000; i++) data = sha.digest(data);
            StringBuilder text = new StringBuilder();
            for (byte b : data) text.append(String.format("%02x", b));
            return text.toString();
        } catch (java.security.NoSuchAlgorithmException e) { throw new IllegalStateException(e); }
    }

    JSONObject award(String id) {
        for (int i = 0; i < awards.length(); i++) if (("|" + id + "|").contains("|" + awards.optJSONObject(i).optString("id") + "|")) return awards.optJSONObject(i);
        return new JSONObject();
    }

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
            if (award.has("daily") && challenges(award.optString("game").equals("deltarune")).optInt("total") >= award.optInt("daily")) earned = true;
            if (earned || award.has("wins") && won.size() >= award.optInt("wins")) ids.add(award.optString("id"));
        }
        return unlock(ids);
    }

    // ===[ What is new since the player looked ]===

    void started() {
        int today = Surprises.dayNumber();
        set("visits", number("visits.day", 0) == today ? number("visits", 0) + 1 : 1);
        set("visits.day", today);
        for (String page : new String[] { "awards", "wardrobe" }) if (!prefs.contains("seen." + page)) looked(page); // what is there before the first look is not new
    }

    void looked(String page) { prefs.edit().putLong("seen." + page, System.currentTimeMillis()).apply(); }

    boolean isNew(String award, String page) { return award != null && earned(award) > prefs.getLong("seen." + page, Long.MAX_VALUE); }

    int newAwards(boolean deltarune) {
        int count = 0;
        for (int i = 0; i < awards.length(); i++) if (isOf(awards.optJSONObject(i), deltarune) && isNew(awards.optJSONObject(i).optString("id"), "awards")) count++;
        return count;
    }

    int newClothes() {
        int count = 0;
        for (int i = 0; i < wardrobe.length(); i++) if (!wardrobe.optJSONObject(i).isNull("award") && isNew(wardrobe.optJSONObject(i).optString("award"), "wardrobe")) count++;
        return count;
    }

    // ===[ Records of the dojo ]===

    static String time(double seconds) {
        long tenths = Math.round(seconds * 10);
        return String.format(Locale.ROOT, "%d:%02d.%d", tenths / 600, tenths / 10 % 60, tenths % 10);
    }

    String record(String title) {
        JSONObject r = json("dojo.records").optJSONObject(title);
        int tries = r == null ? 0 : r.optInt("tries");
        String lost = tries > 0 ? tries + (tries == 1 ? " try" : " tries") : null;
        if (r == null || !r.has("best")) return lost;
        int streak = r.optInt("streak"), longest = r.optInt("longest");
        return time(r.optDouble("best")) + (r.optBoolean("noHit") ? ", no hits" : "") + (streak > 1 ? ", streak " + streak : "")
            + (longest > Math.max(streak, 1) ? ", longest " + longest : "") + (lost != null ? ", " + lost + " since" : "");
    }

    /** Fights until you fall, again and again in another order. No boss comes twice in a row. */
    static int[] endlessOrder(List<Integer> bosses, Random luck) {
        List<Integer> all = new ArrayList<>(), next = new ArrayList<>(bosses);
        while (all.size() < 100) { // BS_DOJO_MAX
            Collections.shuffle(next, luck);
            if (!all.isEmpty() && all.get(all.size() - 1).equals(next.get(0))) Collections.reverse(next);
            all.addAll(next);
        }
        return all.subList(0, 100).stream().mapToInt(i -> i).toArray();
    }

    /** What to tell the player after it. */
    String endless(int won, String key, boolean practice) {
        String text = won == 1 ? "1 fight won before the end." : won + " fights won before the end.";
        int best = number(key, 0);
        if (practice) return text + "\nPractice is not recorded.";
        if (won > best) set(key, won);
        return text + (won > best ? best > 0 ? "\nNew best! Before: " + best : "\nThat is one to beat." : best > 0 ? "\nBest: " + best : "");
    }

    int tries(String title) {
        JSONObject record = json("dojo.records").optJSONObject(title);
        return record == null ? 0 : record.optInt("tries");
    }

    JSONArray bestSplits(String title) {
        JSONObject record = title == null ? null : json("dojo.records").optJSONObject(title);
        return record == null ? null : record.optJSONArray("splits");
    }

    /** The time now, and how far from the best run: "1:12.4 (-3.2)". */
    static String split(List<Double> splits, JSONArray best) {
        int last = splits.size() - 1;
        return time(splits.get(last)) + (best == null || best.length() <= last ? "" : String.format(Locale.ROOT, " (%+.1f)", splits.get(last) - best.optDouble(last)));
    }

    /** `title` is null for what is not recorded. Returns what to tell the player, or null. */
    String finish(int won, int of, double seconds, int hits, List<Double> splits, String title, boolean practice) {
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
                if (of > 1 && seconds < best) r.put("splits", splits.isEmpty() ? null : new JSONArray(splits)); // none from before version 0.44
                int streak = r.optInt("streak") + 1;
                if (r.optInt("tries") > 0) lines.add("It took " + (r.optInt("tries") + 1) + " tries");
                r.remove("tries");
                r.put("best", Math.min(best, seconds)).put("noHit", r.optBoolean("noHit") || hits == 0).put("wins", r.optInt("wins") + 1)
                    .put("streak", streak).put("longest", Math.max(streak, r.optInt("longest")));
                if (streak > 1) lines.add(streak + " wins in a row");
            } else r.put("streak", 0).put("tries", r.optInt("tries") + 1);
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

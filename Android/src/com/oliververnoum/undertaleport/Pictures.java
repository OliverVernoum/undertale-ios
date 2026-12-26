package com.oliververnoum.undertaleport;

import android.graphics.*;
import java.io.File;
import java.util.*;
import org.json.JSONObject;

/** Pictures.swift: small ones for the achievements, the wardrobe and the icon on the home screen, cut once from each file of the player's games. */
final class Pictures {
    private final MainActivity main;
    private final File folder;
    private final Map<String, Bitmap> cache = new HashMap<>();
    private boolean working;

    Pictures(MainActivity main) { this.main = main; folder = new File(main.getFilesDir(), "pictures"); }

    Bitmap get(String name) {
        if (pretending && (name.startsWith("talk_") || name.startsWith("walk_"))) return main.art.heart(0, false);
        Bitmap known = cache.get(name);
        if (known == null && (known = BitmapFactory.decodeFile(new File(folder, name + ".png").getPath())) != null) cache.put(name, known);
        return known;
    }

    /** For the photographs in the emulator, which has no game. */
    private boolean pretending;
    boolean pretends() { return pretending; }
    void pretend() { pretending = true; for (String name : new String[] { "talk_spr_temmie_lt_0", "talk_spr_temmie_lt_1", "ut_ruins", "walk_papyrus_0", "walk_susie_0" }) cache.put(name, main.art.heart(0, false)); }

    private static String talk(String[] parts, int k) { return "talk_" + parts[1].toLowerCase(Locale.ROOT) + "_" + parts[k]; }

    /** Who speaks, as in hosts.json: chapter, sprite and its one or two frames. Empty if there are none. */
    Bitmap[] face(String face) {
        String[] parts = face.split(" ");
        List<Bitmap> found = new ArrayList<>();
        for (int k = 2; k < parts.length; k++) if (get(talk(parts, k)) != null) found.add(get(talk(parts, k)));
        return found.toArray(new Bitmap[0]);
    }

    void makeIfNeeded() {
        if (working || main.inGame || main.isBusy()) return;
        TreeMap<String, TreeSet<String>> wanted = new TreeMap<>(); // by chapter, 0 = UNDERTALE
        for (int i = 0; i < main.store.awards.length(); i++) want(wanted, main.store.awards.optJSONObject(i).optString("id"), main.store.awards.optJSONObject(i).optString("icon"));
        for (JSONObject item : main.store.cosmetics("icon")) want(wanted, "icon_" + item.optString("id"), item.optString("value"));
        for (int i = 0; i < main.store.walkers.length(); i++) for (int frame = 0; frame < main.store.walkers.optJSONObject(i).optInt("frames"); frame++)
            want(wanted, "walk_" + main.store.walkers.optJSONObject(i).optString("id") + "_" + frame, main.store.walkers.optJSONObject(i).optString("sprite") + " " + frame);
        for (Iterator<String> hosts = main.store.hosts.keys(); hosts.hasNext();) {
            JSONObject host = main.store.hosts.optJSONObject(hosts.next());
            for (String kind : new String[] { "faces", "reactFaces", "stand", "scenery" }) for (int i = 0; host.has(kind) && i < host.optJSONArray(kind).length(); i++) {
                String[] parts = host.optJSONArray(kind).optString(i).split(" ");
                for (int k = 2; k < parts.length; k++) want(wanted, talk(parts, k), parts[0] + " " + parts[1] + " " + parts[k]);
            }
        }
        List<String[]> work = new ArrayList<>();
        for (Map.Entry<String, TreeSet<String>> part : wanted.entrySet()) {
            File data = part.getKey().equals("0") ? main.store.data(false) : new File(main.store.folder(true), "chapter" + part.getKey() + "_windows/data.win");
            String list = String.join("\n", part.getValue()), mark = "2 " + data.length() + " " + list.hashCode();
            if (data.isFile() && !mark.equals(main.store.prefs.getString("pictures." + part.getKey(), ""))) work.add(new String[] { part.getKey(), mark, list, data.getPath() });
        }
        if (work.isEmpty()) { offer(); return; }
        working = true;
        folder.mkdirs();
        // On the GL thread, so that no game can start in between
        for (String[] part : work) main.gl.queueEvent(() -> {
            if (Engine.isRunning()) return; // another time
            int made = Engine.makeIcons(part[2], part[3], folder.getPath());
            android.util.Log.i("Pictures", part[0] + ": " + made);
            main.store.set("pictures." + part[0], part[1]);
        });
        main.gl.queueEvent(() -> main.runOnUiThread(() -> { working = false; cache.clear(); main.refreshIfIdle(); offer(); }));
    }

    private static void want(Map<String, TreeSet<String>> wanted, String name, String icon) {
        int space = icon.indexOf(' ');
        if (space > 0) wanted.computeIfAbsent(icon.substring(0, space), k -> new TreeSet<>()).add(name + icon.substring(space));
    }

    // ===[ The icon on the home screen: Android fixes the app's own when it is installed, but a shortcut may have any picture, and updates leave it alone ]===

    private android.content.pm.ShortcutManager shortcuts() {
        return android.os.Build.VERSION.SDK_INT >= 26 ? main.getSystemService(android.content.pm.ShortcutManager.class) : null;
    }

    /** What a long press on the app's icon offers: each game, with where the player is. */
    void quickStarts(Menus pages) {
        if (shortcuts() == null) return;
        List<android.content.pm.ShortcutInfo> list = new ArrayList<>();
        for (boolean dr : new boolean[] { false, true }) if (main.store.has(dr)) {
            String name = dr ? "DELTARUNE" : "UNDERTALE", where = pages.there(dr, null);
            list.add(new android.content.pm.ShortcutInfo.Builder(main, dr ? "deltarune" : "undertale").setShortLabel(name).setLongLabel(where == null ? name : name + ": " + where)
                .setRank(list.size()).setIcon(android.graphics.drawable.Icon.createWithBitmap(main.art.heart(0, false)))
                .setIntent(new android.content.Intent(android.content.Intent.ACTION_MAIN).setClass(main, MainActivity.class).putExtra("play", dr ? "deltarune" : "undertale")).build());
        }
        try { shortcuts().setDynamicShortcuts(list); } catch (IllegalStateException e) { android.util.Log.w("Shortcuts", e); } // the phone is locked
    }

    boolean canPin() { return shortcuts() != null && shortcuts().isRequestPinShortcutSupported(); }

    private boolean isPinned() {
        for (android.content.pm.ShortcutInfo known : shortcuts().getPinnedShortcuts()) if (known.getId().equals("icon")) return true;
        return false;
    }

    /** Once, as soon as there is a game: nobody would look for it. */
    private void offer() {
        if (main.tv || main.store.on("icon.asked") || !main.store.has(false) || !canPin() || isPinned() || main.inGame || main.isBusy()) return;
        main.store.set("icon.asked", true);
        main.ask("Put the heart from your game on your home screen?\n\nIt opens the game and stays through updates. In the Wardrobe you can change it to a save point or a face.", "Add the heart", this::putIcon);
    }

    /** Changes the icon that is there, or asks to put one there. */
    void putIcon() {
        String id = main.store.worn("icon").optString("id");
        Bitmap picture = id.equals("heart") ? main.art.heart(0, false) : get("icon_" + id);
        if (!canPin() || picture == null) return;
        int size = 432; // an adaptive icon: 108 dp of which the middle 72 are sure to show
        Bitmap icon = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888);
        Canvas canvas = new Canvas(icon);
        canvas.drawColor(0xFF000000);
        int side = Math.max(1, size / 2 / picture.getWidth()) * picture.getWidth(), at = (size - side) / 2;
        canvas.drawBitmap(picture, null, new Rect(at, at, at + side, at + side), new Paint());
        android.content.pm.ShortcutInfo shortcut = new android.content.pm.ShortcutInfo.Builder(main, "icon").setShortLabel("Undertale")
            .setIcon(android.graphics.drawable.Icon.createWithAdaptiveBitmap(icon))
            .setIntent(new android.content.Intent(android.content.Intent.ACTION_MAIN).setClass(main, MainActivity.class)).build();
        if (isPinned()) shortcuts().updateShortcuts(Collections.singletonList(shortcut)); else shortcuts().requestPinShortcut(shortcut, null);
    }
}

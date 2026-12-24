package com.oliververnoum.undertaleport;

import java.util.*;
import org.json.JSONObject;

/** What is on the pages; the same choices as in the iOS app. */
final class Menus {
    private final MainActivity main;
    private final Store store;
    private final String line = Surprises.line();

    Menus(MainActivity main) { this.main = main; store = main.store; }

    private Page page(String title, String scene) { return new Page(main, title, scene, main.inGame); }

    Page chooser() {
        main.deltarune = false;
        Page page = page("GAMES", "cave").box(null);
        boolean any = false;
        for (boolean dr : new boolean[] { false, true }) {
            if (!store.has(dr)) continue;
            any = true;
            page.button(dr ? "DELTARUNE" : "UNDERTALE", null, () -> { main.deltarune = dr; main.open(this::home); });
        }
        page.button(store.has(true) ? "Add to DELTARUNE" : "Add DELTARUNE", "From its zip files, one or several", () -> main.pickGame(true));
        if (!store.has(false)) page.button("Add UNDERTALE", "From a zip of your own copy, version 1.08 for Windows", () -> main.pickGame(false));
        if (!any) page.text("The app has no games in it. Zip the game folder of your own copy on a computer, bring it here, and add it.", Art.WHITE);
        return page.box(null).text(line, Art.WHITE);
    }

    Page home() {
        boolean dr = main.deltarune;
        Page page = page(dr ? "DELTARUNE" : "UNDERTALE", dr ? "forge" : "cave").box(null);
        page.button("Play", null, () -> { Game.Run run = new Game.Run(); run.deltarune = dr; main.play(run); });
        page.button("Battle Dojo", null, () -> {
            if (store.on("dojo.spoilers")) main.open(this::dojo);
            else main.ask("Spoilers ahead: the battle list names bosses from the whole game.", "Show battles", () -> { store.set("dojo.spoilers", true); main.open(this::dojo); });
        });
        page.button("Achievements", null, () -> main.open(this::awards));
        page.button("Wardrobe", null, () -> main.open(this::wardrobe));
        if (!dr) page.button("Mods and extras", null, () -> main.open(this::extras));
        page.button("Settings", null, () -> main.open(this::settings));
        page.button("Saves", null, () -> main.open(this::saves));
        return page.end("Games");
    }

    Page pause() {
        Page page = page("PAUSED", "cave").box(null);
        page.button("Resume", null, main::resume);
        if (!main.deltarune) page.button("Mods and extras", null, () -> main.open(this::extras));
        page.button("Settings", null, () -> main.open(this::settings));
        if (main.game.run != null && main.game.run.battles != null) page.button("Restart battle", null, main::restartBattle);
        page.button("Quit", "What was not saved is lost", main::quit);
        return page;
    }

    // ===[ Dojo ]===

    private static final class Battle {
        int id, kind;
        String name, group;
    }
    private static final String[] MARKS = { null, "MINI", "BOSS", "SECRET", "GENOCIDE" };
    private static final int MEW = -1;
    private final Map<Boolean, TreeSet<Integer>> picks = new HashMap<>();

    private List<Battle> battles(boolean dr) {
        List<Battle> list = new ArrayList<>();
        if (!dr && new java.io.File(store.folder(false), "mewmew.pck").isFile() && store.on("extras.madMewMew", true)) {
            Battle b = new Battle();
            b.id = MEW; b.name = "Mad Mew Mew"; b.group = "Mod"; b.kind = 3;
            list.add(b);
        }
        String[] lines = Engine.battles(dr);
        for (int i = 0; i < lines.length; i++) {
            String[] parts = lines[i].split("\t");
            Battle b = new Battle();
            b.id = i; b.name = parts[0]; b.group = parts[1]; b.kind = Integer.parseInt(parts[2]);
            if (dr && !new java.io.File(store.folder(true), "chapter" + b.group.substring(8) + "_windows/data.win").isFile()) continue;
            list.add(b);
        }
        return list;
    }

    private String key(boolean dr, String name, boolean rush) {
        return (dr ? "deltarune|" : "undertale|") + name + (dr ? "" : "|LV " + store.number("dojo.level", 1)) + (rush ? store.on("dojo.heal", true) ? "|heal" : "|no heal" : "");
    }

    private static int[] only(List<Battle> all, String group, Integer... kinds) {
        List<Integer> wanted = Arrays.asList(kinds);
        return all.stream().filter(b -> b.id != MEW && wanted.contains(b.kind) && (group == null || group.equals(b.group))).mapToInt(b -> b.id).toArray();
    }

    private LinkedHashMap<String, int[]> rushes(List<Battle> all, boolean dr) {
        LinkedHashMap<String, int[]> list = new LinkedHashMap<>();
        list.put("Main boss rush", only(all, null, 2));
        list.put("Mini-boss rush", only(all, null, 1));
        list.put("Secret boss rush", only(all, null, 3));
        if (!dr) list.put("Genocide boss rush", only(all, null, 4));
        list.put("Every boss", only(all, null, 1, 2, 3, 4));
        list.put("Main + secret bosses", only(all, null, 2, 3));
        list.put("Regular enemies", only(all, null, 0));
        list.put("Lucky five", only(all, null, 0, 1, 2, 3, 4));
        list.put("Everything", only(all, null, 0, 1, 2, 3, 4));
        for (Battle b : all) if (b.id != MEW && !list.containsKey(b.group + " bosses")) list.put(b.group + " bosses", only(all, b.group, 1, 2, 3, 4));
        list.values().removeIf(fights -> fights.length == 0);
        return list;
    }

    Page dojo() {
        boolean dr = main.deltarune;
        List<Battle> all = battles(dr);
        LinkedHashMap<String, int[]> rushes = rushes(all, dr);
        TreeSet<Integer> picked = picks.computeIfAbsent(dr, k -> new TreeSet<>());
        Page page = page("BATTLE DOJO", "forge").box(null);
        page.button(picked.isEmpty() ? "Pick a rush or a fight" : "Start", picked.isEmpty() ? null : picked.size() + (picked.size() == 1 ? " fight" : " fights"), () -> {
            if (picked.isEmpty()) return;
            Game.Run run = new Game.Run();
            List<Integer> order = new ArrayList<>(picked);
            if (store.on("dojo.shuffle")) Collections.shuffle(order);
            run.deltarune = dr;
            run.battles = order.stream().mapToInt(i -> i).toArray();
            run.mewMew = picked.contains(MEW);
            run.level = store.number("dojo.level", 1);
            run.practice = store.number("dojo.practice", 0);
            run.heal = store.on("dojo.heal", true);
            run.slow = store.on("dojo.slow");
            if (picked.size() == 1) { for (Battle b : all) if (picked.contains(b.id)) run.title = key(dr, b.group + ": " + b.name, false); }
            else for (Map.Entry<String, int[]> rush : rushes.entrySet())
                if (!rush.getKey().equals("Lucky five") && run.title == null && set(rush.getValue()).equals(picked)) run.title = key(dr, rush.getKey(), true);
            main.play(run);
        });
        if (!dr) {
            int[] levels = new int[20];
            String[] names = new String[20];
            for (int i = 0; i < 20; i++) { levels[i] = i + 1; names[i] = "LV " + (i + 1); }
            page.pick("Your LV", "dojo.level", 1, levels, names);
        }
        page.toggle("Heal between fights", null, "dojo.heal", true, main::refresh).toggle("Random order", null, "dojo.shuffle", false, null)
            .pick("Practice", "dojo.practice", 0, new int[] { 0, 1, 2 }, new String[] { "Off", "No damage", "Endless HP" })
            .toggle("Slow motion", null, "dojo.slow", false, null).note("Practice and slow motion are not recorded.");
        page.box("Rushes");
        for (Map.Entry<String, int[]> rush : rushes.entrySet()) {
            boolean lucky = rush.getKey().equals("Lucky five");
            String best = lucky ? null : store.record(key(dr, rush.getKey(), true));
            page.button(rush.getKey(), lucky ? "Five random fights" : rush.getValue().length + " fights" + (best != null ? ": " + best : ""), () -> {
                List<Integer> fights = new ArrayList<>(set(rush.getValue()));
                if (lucky) { Collections.shuffle(fights); fights = fights.subList(0, Math.min(5, fights.size())); }
                picked.clear();
                picked.addAll(fights);
                main.refresh();
            });
        }
        if (!picked.isEmpty()) page.button("Clear", null, () -> { picked.clear(); main.refresh(); });
        String group = "";
        for (Battle b : all) {
            if (!b.group.equals(group)) page.box(group = b.group);
            boolean chosen = picked.contains(b.id);
            page.line((chosen ? "* " : "") + b.name, store.record(key(dr, b.group + ": " + b.name, false)), MARKS[b.kind], chosen, () -> {
                if (chosen) picked.remove(b.id);
                else {
                    if (b.id == MEW) picked.clear(); else picked.remove(MEW); // she is always alone
                    picked.add(b.id);
                }
                main.refresh();
            });
        }
        return page.end("Home");
    }

    private static TreeSet<Integer> set(int[] list) {
        TreeSet<Integer> set = new TreeSet<>();
        for (int i : list) set.add(i);
        return set;
    }

    // ===[ Achievements and wardrobe ]===

    Page awards() {
        boolean dr = main.deltarune;
        List<JSONObject> list = new ArrayList<>();
        int have = 0;
        for (int i = 0; i < store.awards.length(); i++) {
            JSONObject award = store.awards.optJSONObject(i);
            if (!Store.isOf(award, dr)) continue;
            list.add(award);
            if (store.earned(award.optString("id")) != 0) have++;
        }
        Page page = page("ACHIEVEMENTS", dr ? "forge" : "ruins").box(null).text(have + " of " + list.size(), Art.YELLOW)
            .toggle("Tell me while I play", null, "awards.popUps", true, null);
        page.note("Assist and practice do not count for fights without a hit. Loading an old save also counts what it has done.").box(null);
        for (JSONObject award : list) {
            long when = store.earned(award.optString("id"));
            boolean secret = when == 0 && award.optBoolean("hidden");
            page.line(secret ? "???" : award.optString("title"), secret ? "A secret." : award.optString("text"),
                when == 0 ? null : android.text.format.DateFormat.getDateFormat(main).format(new Date(when)), when != 0, () -> {});
        }
        return page.end("Back");
    }

    Page wardrobe() {
        String[][] kinds = { { "soul", "Soul colour" }, { "backdrop", "Backdrop" }, { "song", "Menu song" }, { "darkSong", "Song in DELTARUNE's menus" }, { "sounds", "Menu sounds" } };
        Page page = page("WARDROBE", "marsh");
        page.note("Achievements unlock more. The soul's colour shows in the menus and in the Battle Dojo. In a fight, souls that change the rules keep their own colours.");
        for (String[] kind : kinds) {
            page.box(kind[1]);
            String worn = store.worn(kind[0]).optString("id");
            for (JSONObject item : store.cosmetics(kind[0])) {
                String award = item.isNull("award") ? null : item.optString("award");
                boolean open = award == null || store.earned(award) != 0, chosen = worn.equals(item.optString("id"));
                page.line(open ? item.optString("name") : "???", open ? null : hint(award), chosen ? "*" : null, chosen, () -> {
                    if (!open) return;
                    store.set("wardrobe." + kind[0], item.optString("id"));
                    main.settingsChanged();
                    main.refresh();
                });
            }
        }
        return page.end("Back");
    }

    private String hint(String id) {
        for (int i = 0; i < store.awards.length(); i++) {
            JSONObject award = store.awards.optJSONObject(i);
            if (award.optString("id").equals(id) && !award.optBoolean("hidden")) return "For \u201C" + award.optString("title") + "\u201D: " + award.optString("text");
        }
        return "For a secret achievement.";
    }

    // ===[ Extras, settings, saves ]===

    private static int[] upTo(int count) { int[] list = new int[count]; for (int i = 0; i < count; i++) list[i] = i; return list; }

    Page extras() {
        String[] borders = { "Off", "Simple", "Sepia", "Dynamic (area)", "True Lab", "Castle", "Fire", "Water", "Tundra", "Ruins", "Rad" };
        String[] titles = { "Original", "Ruins", "Snowdin", "Waterfall", "Hotland", "Core", "New Home", "True Lab", "Shuffle" };
        Page page = page("EXTRAS", "marsh").box("Mods")
            .toggle("Colored sprites", null, "extras.coloredSprites", false, null)
            .pick("Border, in landscape", "extras.border", 0, upTo(borders.length), borders)
            .toggle("Mad Mew Mew", "Her story door also needs Console content.", "extras.madMewMew", true, null);
        page.pick("Her look (from the next fight)", "extras.mewSkin", main.mewSkin(), upTo(4), new String[] { "Random", "Original (white)", "Coloured", "Detailed" });
        page.box("More").toggle("Console content", null, "extras.consoleContent", false, null)
            .toggle("Battle backgrounds", null, "extras.battleBackgrounds", false, null)
            .toggle("Damaged sprites", "Tears and cracks as an enemy weakens.", "extras.damagedSprites", false, null)
            .toggle("Attack signs", "Blue attacks get stripes across: stand still. Orange ones get stripes along: keep moving.", "extras.attackSigns", false, null)
            .toggle("Item info", "Battles show what the chosen item does.", "extras.itemInfo", false, null);
        page.box("Title screen");
        int unlocked = Engine.unlockedTitles(store.saves(false).getPath()), now = store.number("extras.title", 0);
        for (int i = 0; i < titles.length; i++) {
            int value = i == 8 ? 100 : i;
            boolean open = i == 8 || (unlocked >> i & 1) != 0;
            page.line(titles[i], open ? null : "Save there first", open ? now == value ? "*" : null : "LOCKED", now == value, () -> {
                if (open) { store.set("extras.title", value); main.settingsChanged(); main.refresh(); }
            });
        }
        String[] numbers = new String[101];
        for (int i = 0; i <= 100; i++) numbers[i] = i == 0 ? "The save's own" : i + event(i);
        page.box("Fun value").pick("Choose it", "extras.funValue", 0, upTo(101), numbers)
            .note("The hidden number behind rare events. Set it before you enter the place. The number is saved with your game.");
        page.box(null).button("Original game", "Turns every extra and mod off", () -> {
            android.content.SharedPreferences.Editor edit = store.prefs.edit();
            for (String key : store.prefs.getAll().keySet()) if (key.startsWith("extras.")) edit.remove(key);
            edit.putBoolean("extras.madMewMew", false).putInt("extras.mewSkin", 1).apply();
            main.settingsChanged();
            main.refresh();
        });
        return page.end("Back");
    }

    private static String event(int fun) {
        return fun <= 39 ? ": wrong number song" : fun <= 45 ? ": a call from Sans" : fun <= 50 ? ": a call from Alphys" : fun == 56 || fun == 57 ? ": nightmare word search"
            : fun >= 61 && fun <= 63 ? ": a follower in Hotland" : fun == 65 ? ": sound test room" : fun == 66 ? ": mystery hallway" : fun >= 80 && fun <= 89 ? ": Clam Girl"
            : fun >= 90 ? ": Goner Kid" : "";
    }

    Page settings() {
        Page page = page("SETTINGS", "snow").box("Controls");
        if (main.touch) page.button("Move and resize buttons", null, main::editControls);
        page.toggle("Joystick", "Instead of the D-pad.", "controls.stick", false, null)
            .toggle("Tap the game's menus", null, "controls.touchMenus", true, null)
            .toggle("Handheld look", "The wall and frame in portrait.", "controls.handheld", true, null)
            .slider("Size", "controls.size", 100, 60, 150).slider("Opacity in landscape", "controls.opacity", 50, 10, 100)
            .toggle("Buttons vibrate", null, "controls.haptics", true, null).toggle("Hits vibrate", null, "controls.hitHaptics", true, null)
            .toggle("Fast-forward button", null, "controls.fast", true, null)
            .pick("Fast-forward speed", "controls.fastSpeed", 3, new int[] { 2, 3, 4 }, new String[] { "2 times", "3 times", "4 times" })
            .toggle("Fast-forward music too", null, "controls.fastMusic", true, null);
        page.box("Sound").slider("Master", "masterVolume", 100, 0, 100).slider("Music", "musicVolume", 100, 0, 100).slider("Effects", "effectsVolume", 100, 0, 100)
            .toggle("Menu music", null, "menuMusic", true, null).toggle("Menu sounds", null, "menuSounds", true, null);
        page.box("Picture").toggle("Integer scaling", "Sharper, evenly sized pixels, sometimes with a smaller picture.", "integerScale", false, null)
            .toggle("Reduce flashing", "Softer flashes and less screen shake. It cannot promise to catch every one.", "calm", false, null);
        page.box("Assist").pick("Damage taken", "assist.damage", 100, new int[] { 100, 75, 50, 25, 0 }, new String[] { "Normal", "75%", "Half", "25%", "None" })
            .toggle("Longer mercy", "Twice as long safe after a hit.", "assist.mercy", false, null)
            .toggle("Hold X to skip text", "Stops at the next choice.", "assist.skip", false, null)
            .toggle("Short game over", "Hurries back to your last save.", "assist.retry", false, null);
        if (!main.deltarune) page.pick("Run outside of battles", "assist.run", 0, new int[] { 0, 1, 2 }, new String[] { "Off", "Hold X", "Always" });
        page.note("Assist is for both games. The battle dojo ignores it and has its own.");
        page.box("App").text("Version 0." + main.updates.version(), Art.WHITE).toggle("Look for updates", "When the app opens, on GitHub.", "updates.look", true, null)
            .button("Look now", null, () -> main.updates.look(false));
        page.box("About").text("Unofficial, for the owner of the games only. UNDERTALE and DELTARUNE are by Toby Fox. The engine is Butterscotch (AGPL-3.0), "
            + "changed by this project: github.com/OliverVernoum/undertale-ios", Art.GREY);
        return page.end("Back");
    }

    Page saves() {
        Page page = page("SAVES", "ruins").box(null);
        String[] files = store.saves(main.deltarune).list();
        page.text(files == null || files.length == 0 ? "No saves yet." : files.length + " save files.", Art.WHITE);
        page.button("Save a copy", "All saves of this game as one zip", main::pickExport);
        page.button("Bring saves in", "From a zip, also of the PC game's save folder", () ->
            main.ask("Saves with the same name are replaced. The ones from before are kept inside the app.", "Choose a file", main::pickImport));
        return page.end("Back");
    }
}

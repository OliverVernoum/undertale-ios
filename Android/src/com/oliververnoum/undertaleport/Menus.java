package com.oliververnoum.undertaleport;

import java.util.*;
import org.json.JSONObject;

/** What is on the pages; the same choices as in the iOS app. */
final class Menus {
    private final MainActivity main;
    private final Store store;

    Menus(MainActivity main) { this.main = main; store = main.store; }

    private Page page(String title, String scene) { return new Page(main, title, scene, main.inGame); }

    Page chooser() {
        main.deltarune = false;
        Page page = page("GAMES", "cave").box(null);
        boolean any = store.has(false) || store.has(true);
        for (boolean dr : new boolean[] { false, true }) {
            if (!store.has(dr)) continue;
            page.button(dr ? "DELTARUNE" : "UNDERTALE", there(dr, store.has(!dr) && store.number("last", 0) == (dr ? 2 : 1) ? "Last played" : null), () -> {
                store.set("last", dr ? 2 : 1);
                main.deltarune = dr;
                main.open(this::home);
            });
        }
        if (!any) page.text("The app has no games in it. Zip the game folder of your own copy on a computer, " + (main.tv ? "then choose Add and send it here over your Wi-Fi." : "bring it here, and add it."), Art.WHITE);
        if (!store.has(false)) page.button("Add UNDERTALE", "From a zip of your own copy, version 1.08 for Windows", () -> main.pickGame(false));
        page.button(store.has(true) ? "Add to DELTARUNE" : "Add DELTARUNE", "From its zip files, one or several", () -> main.pickGame(true));
        if (!any) page.button("Settings", "icon_settings", null, () -> main.open(this::settings));
        return page;
    }

    /** A setting of the dojo that each game has for itself. */
    private static String own(String key, boolean dr) { return (dr ? "deltarune.dojo." : "dojo.") + key; }

    /** The same buttons in the same order as HomeParts.swift. */
    Page home() {
        main.music.call(null);
        boolean dr = main.deltarune;
        String[] save = newest(dr);
        Page page = page(dr ? "DELTARUNE" : "UNDERTALE", Surprises.scene(save == null ? "" : save[4], dr ? "forge" : "cave")).box(null);
        String where = save == null ? "" : Saves.whereabouts(save);
        page.roomy("Play", "icon_play", save == null ? null : save[1] + "   " + save[2] + "   " + save[3] + (where.isEmpty() ? "" : "\n" + where), () -> { Game.Run run = new Game.Run(); run.deltarune = dr; main.begin(run); });
        page.tiles();
        page.tile("Battle Dojo", "icon_dojo", null, () -> {
            if (store.on(own("spoilers", dr))) main.open(this::dojo);
            else main.ask("Spoilers ahead: the battle list names bosses from the whole game.", "Show battles", () -> { store.set(own("spoilers", dr), true); main.open(this::dojo); });
        });
        page.tile("Saves", "icon_saves", null, () -> main.open(this::saves));
        int awards = store.newAwards(dr), clothes = store.newClothes();
        page.tile("Achievements", "icon_awards", awards > 0 ? awards + " new" : null, () -> main.open(this::awards));
        page.tile("Wardrobe", "icon_wardrobe", clothes > 0 ? clothes + " new" : null, () -> main.open(this::wardrobe));
        if (!dr) page.tile("Extras", "icon_extras", null, () -> main.open(this::extras));
        if (dr && main.pictures.face(store.hosts.optJSONObject("garden.aqua").optJSONArray("faces").optString(0)).length > 0) page.tile("Garden", "icon_flower", null, () -> {
            flower = Garden.FLOWERS[new Random().nextInt(Garden.FLOWERS.length)];
            main.open(this::garden);
        });
        page.tile("Settings", "icon_settings", null, () -> main.open(this::settings));
        page.tile("Fan Fights", "icon_dojo", null, () -> main.open(this::fanFights));
        String begin = store.on("test.dog") ? Surprises.RING : Surprises.line(store.lines, dr), kept = kept(page, "home");
        if (kept != null) begin = kept;
        else if (!begin.equals(Surprises.RING)) { String mood = mood("home", dr); if (mood != null) begin = mood; } // not instead of the phone, which is seldom enough
        page.box(null).typed(null, line -> { keptLine = line; return ""; }, begin, line -> null, line -> {
            if (line.equals(Surprises.RING)) {
                number = "";
                heard = "* (A dialling tone.)";
                main.open(this::phone);
                return null;
            }
            String other = Surprises.line(store.lines, dr);
            while (other.equals(line)) other = store.lines.optString(new Random().nextInt(store.lines.length()));
            return other;
        });
        if (new Random().nextInt(30) == 0 || store.on("test.dog")) page.dog(() -> main.found("ut_dog"));
        return page.end("Games");
    }

    /** As FanFights.swift. */
    Page fanFights() {
        Page page = page("FAN FIGHTS", "ruins").box(null)
            .text("Boss fights made by fans, here with their creators' permission. Each is a game of its own, with its own saves.", Art.WHITE);
        for (FanFight fight : FanFight.ALL) {
            if (!fight.data(store.games()).isFile()) { page.text(fight.name + "\n" + fight.detail + "\nNot added yet.", Art.GREY); continue; }
            page.roomy(fight.name, "icon_dojo", fight.detail, () -> {
                Game.Run run = new Game.Run();
                run.deltarune = true;
                run.fan = fight;
                if (fight.isPage()) main.ask(FanFight.WARNING, "Start", () -> main.begin(run)); else main.begin(run);
            });
        }
        page.box(null).button("Add a fan fight", "From its zip", main::pickFan);
        return page.end("Back");
    }

    /** Somebody from the player's games at the top of a page, with a word for whoever taps them. */
    private Page host(Page page, String name, boolean react) { return host(page, name, react, null); }

    private String keptName, keptLine;

    /** What was said on this page before it was built again, or null. */
    private String kept(Page page, String name) {
        String line = main.again && name.equals(keptName) ? keptLine : null;
        keptName = name;
        page.instant = line != null;
        return line;
    }

    // ===[ What the player did, for moods.json: Life in HomeParts.swift ]===

    /** The last fight since the app started: 1 won, 2 won without a hit, 3 lost, 4 left. */
    private volatile int fight, tries, fell;
    private boolean restored, imported;

    void imported() { imported = true; keptName = null; }

    void fought(int how, int before) {
        fight = how;
        tries = how == 3 ? before + 1 : 0;
        fell = how < 3 && before > 0 ? before + 1 : 0;
        if (how >= 3) main.brokenUntil = System.currentTimeMillis() + 60000;
    }

    private String[] newest(boolean dr) {
        if (main.pictures.pretends()) return dr ? new String[] { "Chapter 2, slot 1", "Kris", "LV 2", "125:05", "Cyber City", "" } : new String[] { "Save", "Chara", "LV 3", "65:05", "Waterfall", "No kills" };
        return store.saves(dr).newest(null);
    }

    /** Where the player left off, for the list of games. */
    String there(boolean dr, String otherwise) {
        String[] save = newest(dr);
        if (save == null) return otherwise;
        String where = Saves.whereabouts(save);
        return where + (where.isEmpty() ? "" : ", ") + save[2];
    }

    private String mood(String page, boolean dr) {
        int today = Surprises.dayNumber(), have = 0, all = 0;
        String game = dr ? "deltarune" : "undertale";
        Map<String, Integer> state = new HashMap<>();
        state.put("fight", fight);
        state.put("tries", tries);
        state.put("fell", fell);
        state.put("sat", main.playedNow / 60);
        state.put("restored", restored ? 1 : 0);
        state.put("imported", imported ? 1 : 0);
        state.put("hour", Calendar.getInstance().get(Calendar.HOUR_OF_DAY));
        state.put("visits", store.number("visits", 0));
        state.put("newAwards", store.newAwards(dr));
        state.put("newClothes", store.newClothes());
        state.put("met", store.json("garden.met").length());
        state.put("backups", store.saves(dr).backups().size());
        String[] save = store.saves(dr).newest(null);
        state.put("save", save == null ? 0 : 1);
        if (save != null) {
            state.put("minutes", Integer.parseInt(save[3].split(":")[0]));
            if (save[5].equals("No kills")) state.put("kills", 0);
            if (!save[4].isEmpty()) state.put("in." + save[4], 1);
        }
        int played = store.number("stats.day." + game, 0);
        if (played > 0) state.put("away", Math.max(0, today - played));
        if (played >= today - 1) state.put("row", store.number("stats.row." + game, 0));
        for (int i = 0; i < store.awards.length(); i++) if (Store.isOf(store.awards.optJSONObject(i), dr)) { all++; if (store.earned(store.awards.optJSONObject(i).optString("id")) != 0) have++; }
        state.put("awards", have);
        state.put("percent", have * 100 / Math.max(1, all));
        JSONObject log = store.challenges(dr);
        state.put("daily", log.optInt("last") == Challenge.day(Calendar.getInstance()) ? 1 : 0);
        state.put("dailyRow", log.optInt("streak"));
        int watered = store.number("garden.watered", 0), row = store.number("garden.row", 0);
        state.put("water", watered >= today ? row : 0);
        state.put("dry", watered > 0 && watered < today - 1 ? 1 : 0);
        state.put("thirsty", dr && row > 1 && watered == today - 1 ? 1 : 0);
        state.put("assist", store.number("assist.damage", 100) < 100 || store.on("assist.mercy") ? 1 : 0);
        JSONObject said = store.json("moods.said");
        String line = Moods.say(store.moods, page, state, said, today);
        if (line != null) store.set("moods.said", said.toString());
        return line;
    }

    /** The line of a conversation in duets.json with this text, and the one after it: null = it is no such line, or was the last. */
    private JSONObject[] duet(String text) {
        for (int i = 0; i < store.duets.length(); i++) for (int k = 0; k < store.duets.optJSONArray(i).length(); k++)
            if (store.duets.optJSONArray(i).optJSONObject(k).optString("text").equals(text)) return new JSONObject[] { store.duets.optJSONArray(i).optJSONObject(k), store.duets.optJSONArray(i).optJSONObject(k + 1) };
        return new JSONObject[2];
    }

    /** `garden`: there two of them talk to each other now and then, and whoever speaks hops. */
    private Page host(Page page, String name, boolean react, Garden garden) {
        JSONObject host = store.hosts.optJSONObject(name);
        org.json.JSONArray faces = host.optJSONArray("faces");
        if (main.pictures.face(faces.optString(0)).length == 0) return page;
        org.json.JSONArray lines = host.optJSONArray("lines"), first = react && host.has("react") ? host.optJSONArray("react") : lines;
        Random random = new Random();
        String kept = react ? null : kept(page, name);
        String mood = kept != null ? null : mood(name, name.endsWith(".deltarune") || garden != null || (name.equals("wardrobe") || name.equals("settings")) && main.deltarune);
        String begin = kept != null ? kept : mood != null ? mood : first.optString(random.nextInt(first.length()));
        return page.box(null).typed(line -> {
            int at = 0;
            keptLine = line;
            JSONObject said = garden == null ? null : duet(line)[0];
            if (garden != null) garden.speaker = said == null ? name.substring(7) : said.optString("who");
            if (said != null) return main.pictures.face(said.optString("face"));
            for (int i = 0; host.has("reactFaces") && i < host.optJSONArray("react").length(); i++)
                if (host.optJSONArray("react").optString(i).equals(line)) return main.pictures.face(host.optJSONArray("reactFaces").optString(i));
            for (int i = 0; i < lines.length(); i++) if (lines.optString(i).equals(line)) at = i;
            return main.pictures.face(faces.optString(at));
        }, line -> {
            for (String[] kind : new String[][] { { "lines", "clips" }, { "react", "reactClips" } }) if (host.has(kind[1]))
                for (int i = 0; i < host.optJSONArray(kind[0]).length(); i++) if (host.optJSONArray(kind[0]).optString(i).equals(line)) return host.optJSONArray(kind[1]).optString(i);
            return "";
        }, begin, line -> {
            JSONObject said = garden == null ? null : duet(line)[0];
            return said == null ? host : store.hosts.optJSONObject("garden." + said.optString("who"));
        }, line -> {
            if (garden != null) {
                JSONObject[] now = duet(line);
                if (now[1] != null) return now[1].optString("text");
                List<String> begins = new ArrayList<>();
                for (int i = 0; i < store.duets.length(); i++) for (int k = 0; k < store.duets.optJSONArray(i).length(); k++)
                    if (now[0] == null && store.duets.optJSONArray(i).optJSONObject(k).optString("who").equals(name.substring(7))) { begins.add(store.duets.optJSONArray(i).optJSONObject(0).optString("text")); break; }
                if (!begins.isEmpty() && random.nextInt(4) == 0) return begins.get(random.nextInt(begins.size()));
            }
            String next;
            do next = lines.optString(random.nextInt(lines.length())); while (next.equals(line));
            return next;
        });
    }

    private String flower = Garden.FLOWERS[0];

    /** The flowers of DELTARUNE's chapter 5, as GardenView.swift: somebody to visit, each with their own song. */
    private boolean watered;

    Page garden() {
        JSONObject met = store.json("garden.met");
        boolean all = met.length() == Garden.FLOWERS.length;
        try {
            met.put(flower, true);
            store.set("garden.met", met.toString());
            main.music.call(new JSONObject().put("sounds", new org.json.JSONArray()).put("songs", new org.json.JSONArray().put(store.hosts.optJSONObject("garden." + flower).optString("song"))));
        } catch (org.json.JSONException e) { throw new IllegalStateException(e); }
        Page page = page("GARDEN", "garden");
        Garden garden = new Garden(main, page, flower, met, name -> { flower = name; main.refresh(); });
        page.add(garden);
        host(page, "garden." + flower, false, garden).note(met.length() + " of " + Garden.FLOWERS.length + " visited");
        int today = Surprises.dayNumber(), last = store.number("garden.watered", 0), row = store.number("garden.row", 0);
        garden.happy = watered;
        garden.days = last >= today - 1 ? Math.min(7, row) : 0;
        watered = false;
        if (last == today || last == today + 1) page.note(row == 1 ? "Watered today." : "Watered " + row + " days in a row.");
        else page.box(null).button("Water the flowers", null, () -> {
            int now = Surprises.watered(last, row, today);
            store.set("garden.watered", today);
            store.set("garden.row", now);
            watered = true;
            main.refresh();
            if (now >= 7) main.found("dr_water");
        });
        if (!all && met.length() == Garden.FLOWERS.length) page.post(() -> main.found("dr_bouquet"));
        return page.end("Back");
    }

    private String number = "", heard = "";

    private Page phone() {
        Page page = page("PHONE", "cave").box(null);
        page.text((number + "----").substring(0, 4), Art.YELLOW);
        for (String row : new String[] { "1 2 3", "4 5 6", "7 8 9", "C 0 Call" }) page.keys(row.split(" "), key -> {
            boolean three = false, jarona = key.equals("Call") && number.equals("5276");
            if (key.equals("C")) number = "";
            else if (!key.equals("Call")) { if (number.length() < 4) number += key; }
            else if (number.length() < 4) heard = "* (A phone number here has four digits.)";
            else {
                boolean[] enough = new boolean[1];
                JSONObject call = store.call(number, () -> enough[0] = true);
                String shop = store.workshop(number, store.asset("workshop.txt"));
                heard = shop != null ? shop : call.optString("text");
                main.music.call(call);
                three = enough[0];
                number = "";
            }
            main.refresh();
            if (three) main.found("ut_phone");
            if (jarona) main.found("dr_jarona");
        });
        return page.box(null).text(heard, Art.WHITE).end("Hang up");
    }

    Page pause() {
        boolean battle = main.game.run != null && main.game.run.battles != null;
        Page page = page("PAUSED", "cave").box(null).twoColumns();
        int minutes = main.playedNow / 60;
        page.button("Resume", minutes > 0 ? minutes + (minutes == 1 ? " minute this time" : " minutes this time") : null, main::resume);
        if (!main.deltarune) page.button("Mods and extras", null, () -> main.open(this::extras));
        page.button("Settings", null, () -> main.open(this::settings));
        if (!main.tv && main.web == null) page.button("Take a photo", null, main::photo); // a television shows no gallery
        if (battle) {
            page.button("Restart battle", null, main::restartBattle);
            page.button("Quit to Dojo", null, () -> { fought(4, 0); main.quit(); });
        } else page.button("Quit to home", null, () -> main.ask("Quit to home? Progress since your last save will be lost.", "Quit", main::quit));
        return page;
    }

    /** `line`: the colour of the area the player is in. */
    Page photo(android.graphics.Bitmap plain, int line) {
        android.graphics.Bitmap framed = Art.framed(plain, store.number("photo.frame", 0), line);
        Page page = page("PHOTO", "cave").picture(framed, "The photo").box(null)
            .pick("Frame", "photo.frame", 0, new int[] { 0, 1, 2 }, new String[] { "None", "White box", "The area's colour" });
        page.button("Save", null, () -> main.savePhoto(framed, false));
        if (android.os.Build.VERSION.SDK_INT >= 29) page.button("Share", null, () -> main.savePhoto(framed, true));
        return page.end("Done");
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
        return (dr ? "deltarune|" : "undertale|") + name + (dr ? "" : "|LV " + store.number("dojo.level", 1)) + (rush ? store.on(own("heal", dr), true) ? "|heal" : "|no heal" : "");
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
        // In the order of the story. Not with a fight missing: its record would be for less.
        int[] flowers = java.util.stream.Stream.of("Aqua", "Seth & Aqua", "Blue & Yellow", "Orange & Green", "Pink", "Flowery").flatMap(name -> all.stream().filter(b -> b.name.equals(name)).limit(1)).mapToInt(b -> b.id).toArray();
        if (dr && flowers.length == 6) list.put("Flower rush", flowers);
        for (Battle b : all) if (b.id != MEW && !list.containsKey(b.group + " bosses")) list.put(b.group + " bosses", only(all, b.group, 1, 2, 3, 4));
        list.values().removeIf(fights -> fights.length == 0);
        return list;
    }

    Page dojo() {
        boolean dr = main.deltarune;
        List<Battle> all = battles(dr);
        LinkedHashMap<String, int[]> rushes = rushes(all, dr);
        TreeSet<Integer> picked = picks.computeIfAbsent(dr, k -> new TreeSet<>());
        Page page = host(page("BATTLE DOJO", "forge"), dr ? "dojo.deltarune" : "dojo", false);
        List<Battle> bosses = new ArrayList<>();
        for (Battle b : all) if (b.kind != 0 && b.id != MEW) bosses.add(b);
        int today = Store.today();
        Challenge challenge = Challenge.of(today, dr, bosses.size());
        if (challenge != null) {
            Battle boss = bosses.get(challenge.boss);
            page.box("Challenge of the day").button(boss.name, challenge.text() + (dr ? "" : ", LV " + challenge.level), () -> {
                Game.Run run = new Game.Run();
                run.deltarune = dr;
                run.battles = new int[] { boss.id };
                run.level = challenge.level;
                run.hits = challenge.rule == 0 ? 3 : 0;
                run.noItems = challenge.rule == 1;
                run.fast = challenge.rule == 2;
                run.challenge = today;
                main.begin(run);
            });
            page.note(store.challengeSummary(today, dr));
        }
        page.box(null);
        page.button(picked.isEmpty() ? "Pick a rush or a fight" : "Start", picked.isEmpty() ? null : picked.size() + (picked.size() == 1 ? " fight" : " fights"), () -> {
            if (picked.isEmpty()) return;
            Game.Run run = new Game.Run();
            List<Integer> order = new ArrayList<>(picked);
            for (Map.Entry<String, int[]> rush : rushes.entrySet()) if (!rush.getKey().equals("Lucky five") && set(rush.getValue()).equals(picked)) { // in the rush's own order
                order.clear();
                for (int id : rush.getValue()) order.add(id);
                break;
            }
            run.shuffled = store.on(own("shuffle", dr));
            if (run.shuffled) Collections.shuffle(order);
            run.deltarune = dr;
            run.battles = order.stream().mapToInt(i -> i).toArray();
            run.mewMew = picked.contains(MEW);
            run.level = store.number("dojo.level", 1);
            rules(run, dr);
            if (picked.size() == 1) { for (Battle b : all) if (picked.contains(b.id)) run.title = key(dr, b.group + ": " + b.name, false); }
            else for (Map.Entry<String, int[]> rush : rushes.entrySet())
                if (!rush.getKey().equals("Lucky five") && run.title == null && set(rush.getValue()).equals(picked)) run.title = key(dr, rush.getKey(), true);
            main.begin(run);
        });
        page.line("Rules", rules(dr), open ? "[-]" : "[+]", false, () -> { open = !open; main.refresh(); });
        if (open) {
            if (!dr) {
                int[] levels = new int[20];
                String[] names = new String[20];
                for (int i = 0; i < 20; i++) { levels[i] = i + 1; names[i] = "LV " + (i + 1); }
                page.pick("Your LV", "dojo.level", 1, levels, names);
            }
            page.toggle("Heal between fights", null, own("heal", dr), true, main::refresh).toggle("Random order", null, own("shuffle", dr), false, main::refresh)
                .toggle("Show times in a rush", "After each fight, beside your best run.", "dojo.splits", true, null)
                .pick("Practice", "dojo.practice", 0, new int[] { 0, 1, 2 }, new String[] { "Off", "No damage", "Endless HP" })
                .toggle("Slow motion", null, "dojo.slow", false, main::refresh)
                .pick("Hits until it is over", "dojo.hits", 0, new int[] { 0, 3, 1 }, new String[] { "As many as you can take", "Three", "One" })
                .toggle("No items", null, "dojo.noItems", false, main::refresh).toggle("1.5x speed", null, "dojo.fast", false, main::refresh);
        }
        if (store.number("dojo.practice", 0) != 0 || store.on("dojo.slow")) page.note("Practice is not recorded.");
        if (bosses.size() > 1) {
            String key = "dojo.endless." + key(dr, "bosses", true);
            int best = store.number(key, 0);
            page.box("Endless").button("Until you fall", "Random bosses, one after the other" + (best > 0 ? "\nBest: " + best + " won" : ""), () -> {
                Game.Run run = new Game.Run();
                run.deltarune = dr;
                List<Integer> ids = new ArrayList<>();
                for (Battle b : bosses) ids.add(b.id);
                run.battles = Store.endlessOrder(ids, new Random());
                run.shuffled = true;
                run.endless = key;
                run.level = store.number("dojo.level", 1);
                rules(run, dr);
                main.begin(run);
            });
        }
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
        if (main.tv || !picked.isEmpty()) page.button("Clear", null, () -> { picked.clear(); main.refresh(); });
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

    private boolean open;

    /** What was chosen under "Rules". */
    private void rules(Game.Run run, boolean dr) {
        run.practice = store.number("dojo.practice", 0);
        run.heal = store.on(own("heal", dr), true);
        run.slow = store.on("dojo.slow");
        run.hits = store.number("dojo.hits", 0);
        run.noItems = store.on("dojo.noItems");
        run.fast = store.on("dojo.fast");
    }

    /** The rules in short, for the page with the list closed. The same words as in DojoView.swift. */
    private String rules(boolean dr) {
        int practice = store.number("dojo.practice", 0), hits = store.number("dojo.hits", 0);
        List<String> all = new ArrayList<>();
        if (!dr) all.add("LV " + store.number("dojo.level", 1));
        all.add(store.on(own("heal", dr), true) ? "healing between fights" : "no healing");
        if (store.on(own("shuffle", dr))) all.add("random order");
        if (practice != 0) all.add(practice == 1 ? "no damage" : "endless HP");
        if (store.on("dojo.slow")) all.add("slow motion");
        if (hits != 0) all.add(hits == 1 ? "one hit" : "three hits");
        if (store.on("dojo.noItems")) all.add("no items");
        if (store.on("dojo.fast")) all.add("1.5x speed");
        return String.join(", ", all);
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
        Page page = host(page("ACHIEVEMENTS", dr ? "forge" : "ruins"), dr ? "awards.deltarune" : "awards", false).box(null).text(have + " of " + list.size(), Art.YELLOW).bar(have, list.size())
            .toggle("Tell me while I play", null, "awards.popUps", true, null);
        List<JSONObject> mine = new ArrayList<>(), rest = new ArrayList<>();
        for (JSONObject award : list) (store.earned(award.optString("id")) != 0 ? mine : rest).add(award);
        mine.sort((a, b) -> Long.compare(store.earned(b.optString("id")), store.earned(a.optString("id"))));
        if (!main.again) all = false;
        int shown = all ? rest.size() : Math.min(5, rest.size());
        if (!rest.isEmpty()) page.box("Next");
        for (JSONObject award : rest.subList(0, shown)) award(page, award);
        if (shown < rest.size()) page.button("Show the other " + (rest.size() - shown), null, () -> { all = true; main.refresh(); });
        String game = dr ? "deltarune" : "undertale";
        page.box("Your numbers").card(Surprises.stats(game, store.number("stats.time." + game, 0), store.number("stats.days." + game, 0), store.json("dojo.records")));
        if (!mine.isEmpty()) page.box("Yours");
        for (JSONObject award : mine) award(page, award);
        page.note("They count in the story and in the dojo. Assist and practice do not count for fights without a hit. Loading an old save also counts what it has done.");
        page.left = () -> store.looked("awards");
        return page.end("Back");
    }

    private boolean all;

    private void award(Page page, JSONObject award) {
        String id = award.optString("id");
        long when = store.earned(id);
        boolean secret = when == 0 && award.optBoolean("hidden");
        page.line(secret ? null : main.pictures.get(id), secret ? "icon_lock" : "icon_awards", secret ? "???" : award.optString("title"), secret ? "A secret." : award.optString("text"),
            when == 0 ? null : store.isNew(id, "awards") ? "NEW" : android.text.format.DateFormat.getDateFormat(main).format(new Date(when)), when != 0, () -> {});
    }

    private boolean chose;

    Page wardrobe() {
        String[][] kinds = { { "icon", "App icon" }, { "soul", "Soul colour" }, { "backdrop", "Backdrop" }, { "song", "Menu song" }, { "darkSong", "Song in DELTARUNE's menus" }, { "sounds", "Menu sounds" } };
        int have = 0;
        for (int i = 0; i < store.wardrobe.length(); i++) {
            JSONObject item = store.wardrobe.optJSONObject(i);
            if (store.owns(item)) have++;
        }
        Page page = host(page("WARDROBE", "marsh"), main.deltarune && main.pictures.get("talk_spr_face_flowery_0") != null ? "wardrobe.deltarune" : "wardrobe", chose).box(null).text(have + " of " + store.wardrobe.length(), Art.YELLOW).bar(have, store.wardrobe.length());
        page.left = () -> store.looked("wardrobe");
        chose = false;
        page.note("Achievements unlock more. The soul's colour shows in the menus and in the Battle Dojo. In a fight, souls that change the rules keep their own colours.");
        for (String[] kind : kinds) {
            boolean icons = kind[0].equals("icon");
            if (icons && (main.tv || !main.pictures.canPin() || !store.has(false))) continue;
            page.box(kind[1]);
            if (icons) page.button("Put it on the home screen", null, main.pictures::putIcon);
            String worn = store.worn(kind[0]).optString("id");
            List<JSONObject> items = new ArrayList<>(), locked = new ArrayList<>();
            for (JSONObject item : store.cosmetics(kind[0])) (store.owns(item) ? items : locked).add(item);
            items.addAll(locked.subList(0, Math.min(store.on("workshop") ? 99 : 2, locked.size()))); // the rest is a surprise
            for (JSONObject item : items) {
                String award = item.isNull("award") ? null : item.optString("award");
                boolean open = store.owns(item), chosen = worn.equals(item.optString("id"));
                page.line(open ? picture(kind[0], item, award) : null, !open ? "icon_lock" : kind[0].endsWith("ong") ? "icon_note" : kind[0].equals("sounds") ? "icon_sound" : "icon_extras", open ? item.optString("name") : "???", open ? null : store.on("workshop") ? item.optString("name") + ": call " + item.optString("code") : hint(award), chosen ? "*" : open && store.isNew(award, "wardrobe") ? "NEW" : null, chosen, () -> {
                    if (!open) return;
                    store.set("wardrobe." + kind[0], item.optString("id"));
                    chose = true;
                    main.settingsChanged();
                    main.refresh();
                    if (icons) main.pictures.putIcon();
                });
            }
            if (locked.size() > 2 && !store.on("workshop")) page.text("and " + (locked.size() - 2) + " more to earn", Art.GREY);
            if (icons) page.note("Android fixes the app's own icon when it is installed, and an update brings a plain heart. So yours is a second icon that opens the game: it changes when you choose here, and updates leave it alone. You can take the other one off the home screen.");
        }
        return page.end("Back");
    }

    /** Of a backdrop its picture, of a song or sound the achievement it came from. */
    private android.graphics.Bitmap picture(String kind, JSONObject item, String award) {
        String value = item.optString("value");
        switch (kind) {
            case "icon": return value.isEmpty() ? main.art.heart(0, false) : main.pictures.get("icon_" + item.optString("id"));
            case "soul": return value.equals("rainbow") ? null : main.art.heart(value.isEmpty() ? 0 : Integer.parseInt(value, 16), false);
            case "backdrop": return value.isEmpty() || value.equals("black") ? null : value.startsWith("wall") ? main.art.get("wall", Integer.parseInt(value.substring(4))) : main.art.get("scene_" + value, 0);
            default: return award == null ? null : main.pictures.get(store.award(award).optString("id"));
        }
    }

    private String hint(String id) {
        JSONObject award = store.award(id);
        if (!award.optBoolean("hidden")) return "For \u201C" + award.optString("title") + "\u201D: " + award.optString("text");
        return "For a secret achievement.";
    }

    // ===[ Extras, settings, saves ]===

    private static int[] upTo(int count) { int[] list = new int[count]; for (int i = 0; i < count; i++) list[i] = i; return list; }

    Page extras() {
        String[] borders = { "Simple", "Sepia", "Dynamic (area)", "True Lab", "Castle", "Fire", "Water", "Tundra", "Ruins", "Rad" };
        String[] titles = { "Original", "Ruins", "Snowdin", "Waterfall", "Hotland", "Core", "New Home", "True Lab", "Shuffle" };
        String[] hints = { "", "Save in the Ruins", "Save in Snowdin", "Save in Waterfall", "Save in Hotland", "Save in the Core", "Reach New Home", "Visit the True Lab" };
        int border = store.number("extras.border", 0), fun = store.number("extras.funValue", 0);
        Page page = host(page("EXTRAS", "marsh"), "extras", false).box("Mods")
            .toggle("Colored sprites", "Uses your colour mod when present.", "extras.coloredSprites", false, null)
            .toggle("Borders", "Shown in landscape only.", () -> store.number("extras.border", 0) != 0, on -> {
                if (!on) store.set("extras.lastBorder", border);
                store.set("extras.border", on ? store.number("extras.lastBorder", 3) : 0);
            }, main::refresh);
        if (border != 0) { int[] values = new int[10]; for (int i = 0; i < 10; i++) values[i] = i + 1; page.pick("Border", "extras.border", 0, values, borders); }
        if (store.hasMod(1)) {
            page.toggle("Mad Mew Mew", "Her story door also needs Console content.", () -> store.on("extras.madMewMew", true), on -> {
                store.set("extras.madMewMew", on);
                if (on) store.set("extras.consoleContent", true); // her door is in it
            }, main::refresh);
            if (store.on("extras.madMewMew", true)) page.pick("Her look (from the next fight)", "extras.mewSkin", main.mewSkin(), upTo(store.hasMod(3) ? 4 : 3), new String[] { "Random", "Original (white)", "Coloured", "Detailed" });
        }
        page.box("More").toggle("Console content", null, "extras.consoleContent", false, null)
            .toggle("Battle backgrounds", null, "extras.battleBackgrounds", false, null)
            .toggle("Damaged sprites", "Tears and cracks as an enemy weakens.", "extras.damagedSprites", false, null)
            .toggle("Attack signs", "Blue attacks get stripes across: stand still. Orange ones get stripes along: keep moving.", "extras.attackSigns", false, null)
            .toggle("Item info", "Battles show what the chosen item does.", "extras.itemInfo", false, null);
        page.box("Title screen");
        int unlocked = Engine.unlockedTitles(store.saves(false).folder().getPath()), now = store.number("extras.title", 0);
        for (int i = 0; i < titles.length; i++) {
            int value = i == 8 ? 100 : i;
            boolean open = i == 0 || i == 8 || (unlocked >> i & 1) != 0;
            page.line(titles[i], open ? null : hints[i], open ? now == value ? "*" : null : "LOCKED", now == value, () -> {
                if (open) { store.set("extras.title", value); main.settingsChanged(); main.refresh(); }
            });
        }
        page.box("Fun value").toggle("Choose it", null, () -> store.number("extras.funValue", 0) != 0, on -> store.set("extras.funValue", on ? 66 : 0), main::refresh);
        if (fun != 0) {
            page.slider("Fun value", "extras.funValue", 66, 1, 100, value -> value + ": " + event(value));
            if (fun == 66) page.line("* (A grey door.)", null, null, false, () -> main.open(() -> {
                Page door = page("", "black").box(null).text("* (It's very quiet in here.)\n\n* (You feel like somebody was here a moment ago.)", Art.GREY);
                door.end("Leave").post(() -> main.found("ut_door"));
                return door;
            }));
        }
        page.note("The hidden number behind rare events. Set it before you enter the place. 61, 62, 63 and 65 stay a matter of luck even then, so leave and come back. The number is saved with your game.");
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
        return fun <= 39 ? "Wrong number song (Snowdin)" : fun <= 45 ? "A phone call from Sans (Snowdin)" : fun <= 50 ? "A phone call from Alphys (Snowdin)"
            : fun == 56 || fun == 57 ? "Nightmare word search (Snowdin)" : fun >= 61 && fun <= 63 ? "A Gaster follower (Hotland)"
            : fun == 65 ? "Sound test room (Snowdin fishing rod, later in the game)" : fun == 66 ? "Mystery hallway (Waterfall)"
            : fun >= 80 && fun <= 89 ? "Clam girl (Waterfall)" : fun >= 90 ? "Goner Kid (Waterfall)" : "No known event";
    }

    Page settings() {
        Page page = host(page("SETTINGS", "snow"), "settings", false).box(null);
        page.button("Controls", null, () -> main.open(this::controls));
        if (main.touch) page.toggle("Joystick", "Instead of the D-pad.", () -> store.movement() != 0, on -> store.set("controls.style", on ? 1 : 0), null);
        if (!main.deltarune && store.has(false)) page.button("Mod files", "icon_mods", null, () -> {
            if (main.inGame) main.say("Quit the game to change this."); else main.open(this::mods);
        });
        page.box("Sound").slider("Master", "masterVolume", 100, 0, 100).slider("Music", "musicVolume", 100, 0, 100).slider("Effects", "effectsVolume", 100, 0, 100)
            .toggle("Menu music", null, "menuMusic", true, null).toggle("Menu sounds", null, "menuSounds", true, null);
        page.box("Picture").toggle("Integer scaling", "Sharper, evenly sized pixels, sometimes with a smaller picture.", "integerScale", false, null)
            .toggle("Reduce flashing", "Softer flashes and less screen shake. The menus stay still.", "calm", false, null)
            .note("Reduce flashing lowers sudden changes of brightness. It cannot promise to catch every one.");
        page.box("Assist").pick("Damage taken", "assist.damage", 100, new int[] { 100, 75, 50, 25, 0 }, new String[] { "Normal", "75%", "Half", "25%", "None" })
            .toggle("Longer mercy", "Twice as long safe after a hit.", "assist.mercy", false, null)
            .toggle("Hold X to skip text", "Stops at the next choice.", "assist.skip", false, null)
            .toggle("Short game over", "Hurries back to your last save.", "assist.retry", false, null);
        if (!main.deltarune) page.pick("Run outside of battles", "assist.run", 0, new int[] { 0, 1, 2 }, new String[] { "Off", "Hold X", "Always" });
        page.note("For both games. The battle dojo ignores these and has its own.");
        if (!main.inGame && !main.deltarune && store.has(false)) page.box("Game").button("Bring in another copy", "From a zip of UNDERTALE 1.08. Saves are kept.", () -> main.pickGame(false));
        if (Discord.isId(Discord.id)) page.box("Discord").toggle("Show what I play", main.discord.installed() ? "Your Discord friends see the game and the place." : "Needs the Discord app, signed in, on this device.", "discord", false, main.discord::look);
        page.box("Updates").button("Look for an update", null, () -> main.updates.look(false));
        page.toggle("Look when the app starts", null, "updates.look", true, null)
            .note("This is version 0." + main.updates.version() + ". Saves and games stay when a new one is installed.");
        page.box(null).button("Save an error report", "What the app did last, as a text file to send", main::pickReport);
        page.button("About and licences", null, () -> main.open(this::about));
        return page.end("Done");
    }

    private Page controls() {
        Page page = page("CONTROLS", "snow");
        if (main.touch) {
            page.box("Touch").toggle("Touch controls", null, "controls.touch", true, main::showControls)
                .pick("Movement", "controls.style", store.movement(), new int[] { 0, 1, 2 }, new String[] { "D-pad", "Joystick", "Floating joystick" })
                .pick("Portrait look", "controls.look", store.wall(), new int[] { 0, 1, 2, 3, 4, 5, 6, 7, -1 },
                    new String[] { "Follow the area", "Ruins", "Snowdin", "Waterfall", "Hotland", "CORE", "New Home", "True Lab", "Off" })
                .slider("Opacity (not in the portrait look)", "controls.opacity", 50, 10, 100).slider("Size", "controls.size", 100, 60, 150)
                .toggle("Tap the game's menus", "Tap a choice to pick it, beside it to go back. Hold and slide to look before you let go. Swipe to turn a page.", "controls.touchMenus", true, null)
                .toggle("Buzz when I press", null, "controls.haptics", true, null).toggle("Buzz on hits", "Taken and landed.", "controls.hitHaptics", true, null);
            page.button("Edit layout", null, main::editControls);
            page.button("Reset layout", null, () -> main.ask("Reset all control positions and sizes?", "Reset", () -> { store.prefs.edit().remove("controls.layouts").apply(); main.pad.layoutGame(); }));
        }
        page.box("Fast-forward");
        if (!main.tv) page.toggle("Show the button", null, "controls.fast", true, null);
        page.toggle("Tap instead of hold", "One press starts it, the next ends it.", "controls.fastTap", false, null)
            .pick("Speed", "controls.fastSpeed", 3, new int[] { 2, 3, 4 }, new String[] { "2x", "3x", "4x" })
            .toggle("Speed up music too", "Keeps scenes that follow the music in step.", "controls.fastMusic", true, null)
            .note(main.tv ? "Fast-forward on the remote, or R1 or R2 on a controller." : "The >> button, R1 or R2 on a controller, fast-forward on a remote, or Tab on a keyboard.");
        if (main.tv) remoteKeys(page.box("Remote and controller")); else page.box("Controller");
        if (main.touch) page.toggle("Hide touch controls when one is used", null, "controls.hide", true, main::showControls);
        else if (!main.tv) page.text("On a remote: OK is Z, play/pause is X, the menu button is C, back pauses.", Art.WHITE);
        for (int i = 0; i < MainActivity.BUTTONS.length; i++)
            page.pick("Button " + new String[] { "A", "B", "X", "Y", "L1" }[i], "controls.button" + i, MainActivity.ACTIONS[i], new int[] { 0, 1, 2, 3, 4 }, new String[] { "Z: confirm", "X: cancel, run", "C: menu", "Fast-forward", "Nothing" });
        return page.note("In the menus A always chooses and B goes back. The right stick moves the red half in Mad Mew Mew's fight. Select pauses.").end("Back");
    }

    private Page remoteKeys(Page page) {
        for (String[] key : new String[][] { { "OK", "confirm (Z)" }, { "Play/Pause or Rewind", "cancel, run, skip text (X)" }, { "Menu (\u2261)", "the game's menu (C)" },
            { "Fast-forward", "hold to speed up" }, { "Back", "pause" }, { "Controller", "A confirm, B cancel, X, Y or Start menu, Select pause, R1 or R2 fast" } })
            page.text(key[0] + ": " + key[1], Art.WHITE);
        return page;
    }

    /** Shown on a television before the first game. */
    Page remote(Game.Run run) {
        Page page = remoteKeys(page("THE REMOTE", "cave").box(null)).box(null);
        page.button("Play", null, () -> {
            store.set("tv.keys.seen", true);
            main.back();
            main.begin(run);
        });
        return page.note("You find this again under Settings, Controls.");
    }

    private Page mods() {
        String[][] kinds = { { "Colour mod", "A data.win with coloured sprites." }, { "Mad Mew Mew", "MMMP.exe, or a .pck made from it." },
            { "Border mod", "Without it, borders are our own designs." }, { "Her picture", "A PNG for Mad Mew Mew's Detailed look." } };
        Page page = page("MOD FILES", "marsh");
        for (int i = 0; i < kinds.length; i++) {
            int kind = i;
            page.box(kinds[i][0]).text(store.hasMod(i) ? "Installed" : "Not installed", Art.WHITE).button(store.hasMod(i) ? "Replace" : "Choose a file", kinds[i][1], () -> main.pickMod(kind));
            if (store.hasMod(i)) page.button("Remove", null, () -> main.ask("Remove this mod?", "Remove", () -> { store.removeMod(kind); main.settingsChanged(); main.refresh(); }));
        }
        return page.note("They only stay on this device.").end("Back");
    }

    private Page about() {
        Page page = page("ABOUT", "cave").box(null)
            .text("An unofficial fan project, not made or endorsed by Toby Fox. It comes without any game files: you need your own copies of the games. UNDERTALE and DELTARUNE belong to Toby Fox.", Art.WHITE)
            .text("It runs on Butterscotch, a free GameMaker engine. The app and the engine are free software under the GNU AGPL 3, without any warranty.", Art.WHITE);
        page.button("Source code", null, () -> main.web("https://github.com/OliverVernoum/undertale-ios"));
        page.box("Licences");
        for (String part : store.asset("licences.txt").trim().split("\\n\\s*\\n")) { // lines, so that a remote can move through them
            String[] first = part.split("\\n", 2);
            page.line(first[0], first.length > 1 ? first[1] : null, null, false, () -> {});
        }
        return page.end("Back");
    }

    private static String inside(String[] save) {
        if (save == null) return null;
        String where = Saves.whereabouts(save);
        return where + (where.isEmpty() ? "" : ", ") + save[2] + ", " + save[3];
    }

    Page saves() {
        Saves saves = store.saves(main.deltarune);
        List<java.io.File> files = saves.list();
        Page page = host(page("SAVES", "ruins"), main.deltarune ? "saves.deltarune" : "saves", false).box(null);
        page.button("Import PC saves", null, main::pickImport);
        if (!files.isEmpty()) page.button("Export saves", "All as one zip", main::pickExport);
        page.note((main.tv ? "Send from your computer" : "Pick") + " the save files, or a zip of them (on Windows: %LOCALAPPDATA%\\" + (main.deltarune ? "DELTARUNE" : "UNDERTALE")
            + "). Files with the same name are replaced, after your current saves are backed up.");
        for (String[] save : saves.summaries()) page.save(save);
        if (main.deltarune && main.tv) page.box("Steam Cloud").text("On a computer, sign in at store.steampowered.com/account/remotestorage, download the DELTARUNE files called filech\u2026 and dr.ini, then send them with Import PC saves.", Art.GREY);
        if (main.deltarune && !main.tv) page.box("Steam Cloud").button("Get saves from Steam", null, () -> main.web("https://store.steampowered.com/account/remotestorage"));
        if (main.deltarune && !main.tv) page.note("Opens Steam's own page in your browser. Sign in there, find DELTARUNE, download the files called filech\u2026 and dr.ini, then import them above. Steam does not let this app send saves back.");
        if (saves.summaries().isEmpty()) page.box(null).text(files.isEmpty() ? "No saves yet. The game makes the first one at a save point." : files.size() + " files, and no save the app can read yet.", Art.GREY);
        page.box("Backups (choose to restore)");
        List<java.io.File> backups = saves.backups();
        if (backups.isEmpty()) page.text("None yet", Art.GREY);
        int read = 0;
        for (java.io.File backup : backups) page.line(Saves.title(backup), read++ < 20 ? inside(saves.newest(backup)) : null, null, false, () ->
            main.ask("Replace current saves with this backup? Current saves are backed up first.", "Restore", () -> {
                try { saves.putBack(backup); restored = true; keptName = null; main.refresh(); } catch (java.io.IOException | RuntimeException e) { main.say("That did not work: " + e.getMessage()); }
            }));
        return page.end("Done");
    }
}

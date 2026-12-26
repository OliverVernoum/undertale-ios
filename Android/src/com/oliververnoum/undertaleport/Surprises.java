package com.oliververnoum.undertaleport;

import java.util.*;

/** Surprises in Wardrobe.swift: what the box on the start screen says, and the seasons. */
final class Surprises {
    static final String RING = "* (Ring, ring...)\n* (A phone is ringing behind this box.)";

    static String line(org.json.JSONArray lines, boolean dark) {
        Calendar now = Calendar.getInstance();
        int luck = 1 + new Random().nextInt(100);
        if (luck == 33 || luck == 34) return RING;
        if (luck == 66) return "* ...";
        if (luck == 61) return "* (Someone was just here.)";
        switch (today()) {
            case 1224: case 1225: return "* It's snowing on the menu.\n* Happy holidays.";
            case 101: return "* Happy New Year!\n* May it fill you with determination.";
            case 915: return "* On this day, long ago, a child fell into the Underground.";
            case 1031: return dark ? "* On this night, long ago, a new story began." : "* Happy Halloween.\n* Some bats came to visit. They'd like some candy.";
            case 1231: return "* It's the last day of the year.\n* You made it all the way here.";
            case 401: return "* (A dog ate the text that was here.)";
        }
        if (now.get(Calendar.HOUR_OF_DAY) < 5) return "* It's late.\n* Your heart is still awake, too.";
        return lines.optString(luck % lines.length());
    }

    /** What moves behind the menus on this day, month * 100 + day. `dark`: in DELTARUNE's, whose birthday is Halloween. Null = nothing. */
    static String season(int day, boolean dark) {
        if (day >= 1224 && day <= 1226) return "snow";
        if (day == 1231 || day == 101 || day == 1031 && dark) return "confetti";
        if (day == 915) return "petals";
        return day >= 1025 && day <= 1031 ? "bats" : null;
    }

    /** Where a save is, among the pictures there are. */
    static String scene(String place, String otherwise) {
        switch (place) {
            case "Ruins": case "New Home": return "ruins";
            case "Snowdin": case "Cold Place": return "snow";
            case "Waterfall": return "marsh";
            case "Hotland": case "CORE": case "True Lab": return "forge";
            case "Garden": case "Flower Castle": return "garden";
            default: return otherwise;
        }
    }

    /** The garden's sky, by the hour. */
    static String sky(int hour) { return hour >= 7 && hour < 17 ? "day" : hour >= 5 && hour < 21 ? "dusk" : "night"; }

    /** Days in a row that the garden was watered, with today. `last` is tomorrow after a flight to the west. Days are counted from any one day on. */
    static int watered(int last, int row, int today) { return last == today || last == today + 1 ? row : last == today - 1 ? row + 1 : 1; }

    /** The numbers on the page of the achievements: { what, how much }. `records` are those of the dojo. */
    static List<String[]> stats(String game, int seconds, int days, org.json.JSONObject records) {
        int wins = 0, clean = 0, longest = 0;
        for (Iterator<String> keys = records.keys(); keys.hasNext();) {
            String key = keys.next();
            org.json.JSONObject record = records.optJSONObject(key);
            if (record == null || !key.startsWith(game + "|")) continue;
            wins += record.optInt("wins");
            if (record.optBoolean("noHit")) clean++;
            longest = Math.max(longest, record.optInt("longest"));
        }
        return Arrays.asList(new String[] { "Time played", seconds / 3600 + " h " + seconds / 60 % 60 + " min" }, new String[] { "Days played", "" + days },
            new String[] { "Dojo wins", "" + wins }, new String[] { "Won without a hit", "" + clean }, new String[] { "Longest streak", "" + longest });
    }

    /** The number of this day in this time zone. */
    static int dayNumber() { long now = System.currentTimeMillis(); return (int) Math.floorDiv(now + TimeZone.getDefault().getOffset(now), 86400000L); }

    static int today() { Calendar now = Calendar.getInstance(); return (now.get(Calendar.MONTH) + 1) * 100 + now.get(Calendar.DAY_OF_MONTH); }
}

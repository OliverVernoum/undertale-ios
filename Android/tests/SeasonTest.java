package com.oliververnoum.undertaleport;

/** The days of testSurprises in GameTests.swift. */
public final class SeasonTest {
    public static void main(String[] args) throws Exception {
        Object[][] days = { { 1224, "snow", "snow" }, { 1227, null, null }, { 1231, "confetti", "confetti" }, { 101, "confetti", "confetti" }, { 102, null, null },
            { 915, "petals", "petals" }, { 1024, null, null }, { 1025, "bats", "bats" }, { 1031, "bats", "confetti" }, { 1101, null, null } };
        for (Object[] day : days) for (int dark = 0; dark < 2; dark++)
            if (!java.util.Objects.equals(Surprises.season((int) day[0], dark == 1), day[1 + dark])) throw new AssertionError(day[0] + " " + dark);
        for (Object[] hour : new Object[][] { { 0, "night" }, { 4, "night" }, { 5, "dusk" }, { 7, "day" }, { 16, "day" }, { 17, "dusk" }, { 20, "dusk" }, { 21, "night" } })
            if (!Surprises.sky((int) hour[0]).equals(hour[1])) throw new AssertionError(hour[0]);
        for (int[] day : new int[][] { { 0, 0, 9, 1 }, { 9, 3, 9, 3 }, { 8, 3, 9, 4 }, { 7, 3, 9, 1 }, { 10, 3, 9, 3 }, { 11, 3, 9, 1 } })
            if (Surprises.watered(day[0], day[1], day[2]) != day[3]) throw new AssertionError(day[0]);
        StringBuilder stats = new StringBuilder();
        for (String[] one : Surprises.stats("deltarune", 7500, 2, new org.json.JSONObject("{\"deltarune|A|LV 1\": {\"wins\": 2, \"noHit\": true, \"longest\": 2}, \"deltarune|B|LV 1\": {\"wins\": 1, \"longest\": 1}, \"undertale|A|LV 1\": {\"wins\": 9}}"))) stats.append(one[1]).append(';');
        if (!stats.toString().equals("2 h 5 min;2;3;1;2;")) throw new AssertionError(stats);
        java.util.List<Double> now = java.util.Arrays.asList(10.0, 19.5);
        org.json.JSONArray best = new org.json.JSONArray("[12, 18, 25]");
        if (!Store.split(now, best).equals("0:19.5 (+1.5)") || !Store.split(now.subList(0, 1), best).equals("0:10.0 (-2.0)") || !Store.split(now, null).equals("0:19.5")) throw new AssertionError(Store.split(now, best));
        java.util.List<String[]> saves = java.util.Arrays.asList(new String[] { "Chapter 2, slot 1", "Kris", "LV 2", "61:00", "Cyber City", "" }, new String[] { "Chapter 2, slot 1, finished", "Kris", "LV 2", "90:00", "", "" });
        String[][] shown = { { Discord.activity(true, false, saves, 5).toString(), "DELTARUNE", "Chapter 2, Cyber City, LV 2" }, { Discord.activity(false, false, java.util.Collections.emptyList(), 5).toString(), "UNDERTALE", "Just started" },
            { Discord.activity(true, true, null, 5).toString(), "DELTARUNE", "In the Battle Dojo" }, { Discord.activity(null, false, null, 5).toString(), "UNDERTALE / DELTARUNE", "Deciding what to play" } };
        for (String[] one : shown) if (!new org.json.JSONObject(one[0]).getString("name").equals(one[1]) || !new org.json.JSONObject(one[0]).getString("state").equals(one[2])) throw new AssertionError(one[0]);
        System.out.println("Seasons fine");
    }
}

package com.oliververnoum.undertaleport;

import java.util.*;

/** Surprises in Wardrobe.swift: what the box on the start screen says, and the seasons. */
final class Surprises {
    static final String RING = "* (Ring...)\n* (It comes from inside this box.)";

    static String line(org.json.JSONArray lines, boolean dark) {
        Calendar now = Calendar.getInstance();
        int luck = 1 + new Random().nextInt(100);
        if (luck == 33 || luck == 34) return RING;
        if (luck == 66) return "* ...";
        if (luck == 61) return "* (Someone was just here.)";
        switch (today()) {
            case 1224: case 1225: return "* It is snowing on the menu.\n* Nobody ordered this.";
            case 101: return "* A new year.\n* The save files did not notice.";
            case 915: return "* Long ago today, someone fell down a hole.";
            case 1031: return dark ? "* Long ago tonight, someone else woke up." : "* Something flaps above the buttons.\n* It only wants to look.";
            case 1231: return "* The last page of the year.\n* It has been saved.";
            case 401: return "* The dog has replaced this line.";
        }
        if (now.get(Calendar.HOUR_OF_DAY) < 5) return "* It is late.\n* The heart is awake if you are.";
        return lines.optString(luck % lines.length());
    }

    /** What moves behind the menus on this day, month * 100 + day. `dark`: in DELTARUNE's, whose birthday is Halloween. Null = nothing. */
    static String season(int day, boolean dark) {
        if (day >= 1224 && day <= 1226) return "snow";
        if (day == 1231 || day == 101 || day == 1031 && dark) return "confetti";
        if (day == 915) return "petals";
        return day >= 1025 && day <= 1031 ? "bats" : null;
    }

    /** The garden's sky, by the hour. */
    static String sky(int hour) { return hour >= 7 && hour < 17 ? "day" : hour >= 5 && hour < 21 ? "dusk" : "night"; }

    static int today() { Calendar now = Calendar.getInstance(); return (now.get(Calendar.MONTH) + 1) * 100 + now.get(Calendar.DAY_OF_MONTH); }
}

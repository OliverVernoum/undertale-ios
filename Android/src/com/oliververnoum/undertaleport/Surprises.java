package com.oliververnoum.undertaleport;

import android.graphics.*;
import java.util.*;

/** Surprises in Wardrobe.swift: what the box on the start screen says, and snow. */
final class Surprises {
    private static final String[] LINES = {
        "* The menu waits quietly.", "* You smell fresh save files.", "* A small red heart reports for duty.",
        "* Somewhere, a kettle is nearly ready.", "* It is a good day to press a button.",
    };

    static String line() {
        Calendar now = Calendar.getInstance();
        int luck = 1 + new Random().nextInt(100);
        if (luck == 66) return "* ...";
        if (luck == 61) return "* (Someone was just here.)";
        switch ((now.get(Calendar.MONTH) + 1) * 100 + now.get(Calendar.DAY_OF_MONTH)) {
            case 1224: case 1225: return "* It is snowing on the menu.\n* Nobody ordered this.";
            case 101: return "* A new year.\n* The save files did not notice.";
            case 915: return "* Long ago today, someone fell down a hole.";
            case 1031: return "* The menu is dressed as a menu.";
            case 401: return "* The dog has replaced this line.";
        }
        if (now.get(Calendar.HOUR_OF_DAY) < 5) return "* It is late.\n* The heart is awake if you are.";
        return LINES[luck % LINES.length];
    }

    static boolean snows() {
        Calendar now = Calendar.getInstance();
        int day = now.get(Calendar.DAY_OF_MONTH);
        return now.get(Calendar.MONTH) == Calendar.DECEMBER && day >= 24 && day <= 26;
    }

    static void snow(Canvas canvas, int width, int height, float dp) {
        Paint paint = new Paint();
        paint.setColor(0xB0FFFFFF);
        double time = System.currentTimeMillis() % 100000000 / 1000.0, h = height / dp, w = width / dp;
        for (int i = 0; i < 45; i++) {
            float side = i % 3 == 0 ? 6 : 3;
            double y = (time * (18 + i * 7 % 23) + i * 97) % (h + 12) - 12, x = i * 61 % 100 / 100.0 * w + Math.sin(time * 0.6 + i) * 12;
            float px = Math.round(x / 3) * 3 * dp, py = Math.round(y / 3) * 3 * dp;
            canvas.drawRect(px, py, px + side * dp, py + side * dp, paint);
        }
    }
}

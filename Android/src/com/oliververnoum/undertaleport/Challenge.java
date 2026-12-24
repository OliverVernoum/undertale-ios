package com.oliververnoum.undertaleport;

import java.util.*;

/** One battle for each day and game, the same on every device: the sums of Challenge.swift. No Android in here: tests/ChallengeTest.java. */
final class Challenge {
    final int day, boss, level;
    /** 0 three hits end it, 1 no items, 2 half again as fast. */
    final int rule;

    private Challenge(int day, int boss, int level, int rule) { this.day = day; this.boss = boss; this.level = level; this.rule = rule; }

    String text() { return new String[] { "Three hits end it", "No items", "Half again as fast" }[rule]; }

    private static int mix(int x) {
        x = (x >>> 16 ^ x) * 0x45d9f3b;
        x = (x >>> 16 ^ x) * 0x45d9f3b;
        return x >>> 16 ^ x;
    }

    static Challenge of(int day, boolean deltarune, int bosses) {
        if (bosses <= 0) return null;
        int a = mix(day * 2 + (deltarune ? 1 : 0)), b = mix(a + 1), c = mix(b + 1);
        return new Challenge(day, Integer.remainderUnsigned(a, bosses), new int[] { 3, 7, 11, 15, 19 }[Integer.remainderUnsigned(c, 5)], Integer.remainderUnsigned(b, 3));
    }

    /** Days since 1970 by the player's own calendar. */
    static int day(Calendar now) {
        Calendar utc = new GregorianCalendar(TimeZone.getTimeZone("UTC"));
        utc.clear();
        utc.set(now.get(Calendar.YEAR), now.get(Calendar.MONTH), now.get(Calendar.DAY_OF_MONTH));
        return (int) Math.floorDiv(utc.getTimeInMillis(), 86400000L);
    }
}

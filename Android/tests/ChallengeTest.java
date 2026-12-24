package com.oliververnoum.undertaleport;

import java.util.*;

/** The same numbers as testChallenges in GameTests.swift. */
public final class ChallengeTest {
    static void same(Object a, Object b) { if (!a.equals(b)) throw new AssertionError(a + " instead of " + b); }

    public static void main(String[] none) {
        Challenge one = Challenge.of(20811, false, 27), two = Challenge.of(20811, true, 30);
        same(one.boss + " " + one.level + " " + one.text(), "10 19 Three hits end it");
        same(two.boss + " " + two.text(), "1 Half again as fast");
        same(Challenge.of(1, false, 0) == null, true);
        Calendar auckland = new GregorianCalendar(TimeZone.getTimeZone("Pacific/Auckland"));
        auckland.set(2026, Calendar.DECEMBER, 24, 0, 5);
        same(Challenge.day(auckland), 20811);
        System.out.println("Challenge fine");
    }
}

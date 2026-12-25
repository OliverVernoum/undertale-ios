package com.oliververnoum.undertaleport;

/** The days of testSurprises in GameTests.swift. */
public final class SeasonTest {
    public static void main(String[] args) {
        Object[][] days = { { 1224, "snow", "snow" }, { 1227, null, null }, { 1231, "confetti", "confetti" }, { 101, "confetti", "confetti" }, { 102, null, null },
            { 915, "petals", "petals" }, { 1024, null, null }, { 1025, "bats", "bats" }, { 1031, "bats", "confetti" }, { 1101, null, null } };
        for (Object[] day : days) for (int dark = 0; dark < 2; dark++)
            if (!java.util.Objects.equals(Surprises.season((int) day[0], dark == 1), day[1 + dark])) throw new AssertionError(day[0] + " " + dark);
        for (Object[] hour : new Object[][] { { 0, "night" }, { 4, "night" }, { 5, "dusk" }, { 7, "day" }, { 16, "day" }, { 17, "dusk" }, { 20, "dusk" }, { 21, "night" } })
            if (!Surprises.sky((int) hour[0]).equals(hour[1])) throw new AssertionError(hour[0]);
        System.out.println("Seasons fine");
    }
}

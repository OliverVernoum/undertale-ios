package com.oliververnoum.undertaleport;

/** The days of testSurprises in GameTests.swift. */
public final class SeasonTest {
    public static void main(String[] args) {
        Object[][] days = { { 1224, "snow", "snow" }, { 1227, null, null }, { 1231, "confetti", "confetti" }, { 101, "confetti", "confetti" }, { 102, null, null },
            { 915, "petals", "petals" }, { 1024, null, null }, { 1025, "bats", "bats" }, { 1031, "bats", "confetti" }, { 1101, null, null } };
        for (Object[] day : days) for (int dark = 0; dark < 2; dark++)
            if (!java.util.Objects.equals(Surprises.season((int) day[0], dark == 1), day[1 + dark])) throw new AssertionError(day[0] + " " + dark);
        System.out.println("Seasons fine");
    }
}

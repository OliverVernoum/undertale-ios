package com.oliververnoum.undertaleport;

import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.*;
import java.util.zip.*;
import org.json.JSONObject;

/** The saves of SaveSummary's tests in GameTests.swift, and backups there and back. */
public final class SavesTest {
    static void same(Object a, Object b) { if (!a.equals(b)) throw new AssertionError(a + " instead of " + b); }
    static byte[] bytes(String text) { return text.getBytes(StandardCharsets.UTF_8); }

    public static void main(String[] args) throws Exception {
        JSONObject areas = new JSONObject(new String(Files.readAllBytes(new File(args[0]).toPath()), StandardCharsets.UTF_8));
        File files = Files.createTempDirectory("saves").toFile();

        String[] lines = new String[549];
        Arrays.fill(lines, "0");
        lines[0] = "Chara"; lines[1] = "3 "; lines[547] = "90"; lines[548] = "117000.00";
        Saves saves = new Saves(files, false, areas);
        Map<String, byte[]> found = new HashMap<>();
        ByteArrayOutputStream packed = new ByteArrayOutputStream();
        try (ZipOutputStream zip = new ZipOutputStream(packed)) {
            zip.putNextEntry(new ZipEntry("UNDERTALE/File0")); zip.write(bytes(String.join("\r\n", lines)));
            zip.putNextEntry(new ZipEntry("UNDERTALE\\undertale.ini")); zip.write(bytes("one"));
            zip.putNextEntry(new ZipEntry("../../evil.txt")); zip.write(1);
        }
        saves.take("mine.ZIP", new ByteArrayInputStream(packed.toByteArray()), found);
        same(new TreeSet<>(found.keySet()).toString(), "[file0, undertale.ini]");
        saves.add(found);
        same(saves.backups().size(), 0); // there was nothing before
        same(String.join("|", saves.summaries().get(0)), "Save|Chara|LV 3|65:00|Waterfall|No kills");
        lines[11] = "40";
        String[][] steps = { { "202", "20" }, { "45", "4" }, { "52", "1" }, { "53", "1" }, { "54", "1" }, { "57", "2" }, { "203", "16" } };
        for (String[] step : steps) lines[30 + Integer.parseInt(step[0])] = step[1];
        saves.add(Collections.singletonMap("file0", bytes(String.join("\n", lines))));
        same(saves.summaries().get(0)[5], "Genocide so far");
        same(saves.backups().size(), 1);
        saves.putBack(saves.backups().get(0));
        same(saves.summaries().get(0)[5], "No kills");
        same(saves.list().size(), 2);
        same(saves.backups().size(), 2); // the one that was replaced
        boolean refused = false;
        try { saves.add(new HashMap<>()); } catch (IOException e) { refused = true; }
        same(refused, true);

        Saves dark = new Saves(files, true, areas);
        lines = new String[3000];
        Arrays.fill(lines, "0");
        lines[0] = "KRIS"; lines[12] = "1"; lines[2998] = "40228"; lines[2999] = "54000";
        found.clear();
        for (String name : new String[] { "filech4_1", "filech4_4", "filech4_9" }) found.put(name, bytes(String.join("\n", lines)));
        found.put("filech1_0", bytes("junk"));
        found.put("dr.ini", bytes("[G_4_0]\r\nSideB=\"1.000000\"\r\n[G_4_1]\r\nSideB=\"1.000000\"\r\n"));
        dark.add(found);
        same(dark.summaries().size(), 2);
        same(String.join("|", dark.summaries().get(0)), "Chapter 4, slot 2|KRIS|LV 1|30:00|Dark Sanctuary|Weird route");
        same(dark.summaries().get(1)[0], "Chapter 4, slot 2, finished");
        same(Saves.whereabouts(dark.newest(null)), "Chapter 4, Dark Sanctuary");
        System.out.println("Saves fine");
    }
}

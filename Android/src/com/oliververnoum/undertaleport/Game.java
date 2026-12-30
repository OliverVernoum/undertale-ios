package com.oliververnoum.undertaleport;

import android.os.*;
import java.io.File;
import java.util.*;
import java.util.concurrent.ConcurrentLinkedQueue;
import javax.microedition.khronos.egl.EGLConfig;
import javax.microedition.khronos.opengles.GL10;

/** The loop, on the GL thread: GameViewController.tick. The picture is copied to the screen at every refresh, the game steps at its own pace. */
final class Game implements android.opengl.GLSurfaceView.Renderer {
    /** What to run. `battles` null = the story. */
    static final class Run {
        boolean deltarune;
        /** A game of its own; `deltarune` is on with it, so that nothing of UNDERTALE's is. */
        FanFight fan;
        int[] battles;
        int level = 1, practice;
        boolean heal = true, slow, mewMew, noItems, fast, shuffled;
        /** 0 = as many as you can take. */
        int hits;
        /** The day it is the challenge of, 0 = none. */
        int challenge;
        String title;
        /** Until you fall: what its record is kept under. */
        String endless;
        boolean isPractice() { return practice != 0 || slow; }
    }

    private final MainActivity main;
    private int screenW, screenH, fbo, madeWall;
    private long last, lastBuzz;
    private double owed;
    private int soundSpeed, buttonsBefore;
    // Set by the UI thread
    volatile Run run;
    volatile boolean active;
    volatile android.graphics.Rect picture = new android.graphics.Rect(0, 0, 640, 480);
    final ConcurrentLinkedQueue<Integer> typed = new ConcurrentLinkedQueue<>();
    // The dojo's result
    double seconds;
    int hits;
    private final ArrayList<Double> splits = new ArrayList<>();
    /** Of the setting "Tap instead of hold". */
    private boolean fastHeld, fastOn;

    Game(MainActivity main) { this.main = main; }

    @Override public void onSurfaceCreated(GL10 gl, EGLConfig config) {
        boolean lost = Engine.isRunning();
        Engine.newContext();
        fbo = 0;
        if (lost) { // its pictures are gone with the old context
            Engine.stop();
            if (run == null) return; // it was making the look
            main.runOnUiThread(() -> main.left("Android took the picture away while the game was in the background. Your last save is safe.", null));
        }
    }

    @Override public void onSurfaceChanged(GL10 gl, int w, int h) { screenW = w; screenH = h; main.runOnUiThread(main::canDraw); }

    @Override public void onDrawFrame(GL10 gl) {
        if (active && run != null) tick();
        android.graphics.Rect p = picture;
        Engine.present(p.left, p.top, p.width(), p.height(), screenW, screenH, run != null);
    }

    void applySettings() {
        Store s = main.store;
        Run now = run;
        boolean dojo = now != null && now.battles != null, dr = now != null && now.deltarune;
        Engine.volumes(s.volume("masterVolume"), s.volume("musicVolume"), s.volume("effectsVolume"));
        Engine.options(s.on("calm"), s.soul(), dojo ? now.practice : 0);
        if (dojo) Engine.assist(100, false, 0, false, false);
        else Engine.assist(s.number("assist.damage", 100), s.on("assist.mercy"), s.number("assist.run", 0), s.on("assist.retry"), s.on("assist.skip"));
        if (dr) Engine.extras(new int[11]);
        else Engine.extras(new int[] {
            main.portrait() ? 0 : s.number("extras.border", 0), s.number("extras.title", 0), bit("extras.consoleContent"), bit("extras.coloredSprites"),
            bit("extras.battleBackgrounds"), bit("extras.damagedSprites"), bit("extras.attackSigns"), bit("extras.itemInfo"),
            s.on("extras.madMewMew", true) ? 1 : 0, main.mewSkin(), s.number("extras.funValue", 0) });
    }

    private int bit(String key) { return main.store.on(key) ? 1 : 0; }

    private boolean start() {
        Run r = run;
        main.music.stop();
        applySettings();
        seconds = 0;
        hits = 0;
        splits.clear();
        madeWall = 0;
        Engine.awards(r.battles == null && r.fan == null ? main.store.watched(r.deltarune) : "");
        // DELTARUNE is many times larger. UNDERTALE's extras draw into its pages, so they stay loaded.
        android.app.ActivityManager.MemoryInfo memory = new android.app.ActivityManager.MemoryInfo();
        main.getSystemService(android.app.ActivityManager.class).getMemoryInfo(memory);
        Engine.memory(r.deltarune, r.deltarune ? memory.totalMem / 8 : 0);
        String data = (r.fan != null ? r.fan.data(main.store.games()) : main.store.data(r.deltarune)).getPath();
        Engine.rules(r.noItems);
        boolean ok = r.battles == null ? Engine.start(data, (r.fan != null ? main.store.fanSaves(r.fan) : main.store.saves(r.deltarune).folder()).getPath(), fbo)
            : Engine.startDojo(r.mewMew ? 2 : r.deltarune ? 1 : 0, data, main.store.scratch().getPath(), fbo, r.battles, r.level, r.heal);
        applySettings(); // the volumes only reach a sound device that is there
        last = 0;
        soundSpeed = 1;
        return ok;
    }

    private void tick() {
        android.graphics.Rect p = picture;
        fbo = Engine.resize(Math.max(1, p.width()), Math.max(1, p.height()));
        if (!Engine.isRunning()) {
            if (!start()) leave(Engine.error().isEmpty() ? "The game could not be started." : Engine.error());
            main.runOnUiThread(() -> main.loading(false));
            return;
        }
        Run r = run;
        double step = 1.0 / Math.max(1, Engine.hz()), slack = 0.002;
        boolean held = main.pad.fast || main.fastKey || main.fastAxis;
        if (held && !fastHeld) fastOn = !fastOn;
        fastHeld = held;
        boolean fast = main.store.on("controls.fastTap") ? fastOn : held;
        int fastSpeed = main.store.number("controls.fastSpeed", 3);
        double speed = (fast ? fastSpeed : 1) * (r.slow ? 0.5 : 1) * (r.fast ? 1.5 : 1);
        int sound = fast && main.store.on("controls.fastMusic", true) ? fastSpeed : 1;
        if (sound != soundSpeed) Engine.soundSpeed(soundSpeed = sound);
        int most = Math.max(2, (int) Math.ceil(2 * speed));
        long now = System.nanoTime();
        owed = last == 0 ? step : owed + Math.max(0, now - last) / 1e9 * speed;
        last = now;
        for (int steps = 0; owed >= step - slack && steps < most;) {
            owed -= step;
            steps++;
            Engine.beginFrame();
            for (Integer c; (c = typed.poll()) != null;) Engine.text(c);
            main.keys.flush(Engine::key);
            int result = Engine.step(p.width(), p.height(), (float) step);
            feel(Engine.events());
            takeAwards();
            if (result == Engine.EXIT || r.hits > 0 && hits >= r.hits) { finished(); return; }
            if (r.battles != null && !Engine.dojoWaiting()) seconds += step;
            takeSplit(r);
            // A slow phone must still show pictures while it hurries.
            if (steps > 1 && System.nanoTime() - now > 30_000_000) { owed = Math.min(owed, step); break; }
        }
        if (owed >= step - slack) owed = 0; // too far behind: never spiral
        main.menuOpen = Engine.menuOpen();
        main.wantText(!r.deltarune && Engine.wantsText());
        int area = r.deltarune ? Engine.lookArea() : Engine.area();
        if (area != 0 && area != madeWall) {
            madeWall = area;
            File wall = main.art.wallFile(area);
            boolean made = r.deltarune && !wall.isFile() && Engine.saveWall(area, wall.getPath());
            main.runOnUiThread(() -> main.areaChanged(area, made));
        }
    }

    private void feel(int events) {
        if ((events & 1) != 0) hits++;
        if (events == 0 || !main.store.on("controls.hitHaptics", true) || System.currentTimeMillis() - lastBuzz < 120) return;
        lastBuzz = System.currentTimeMillis();
        Vibrator vibrator = main.getSystemService(Vibrator.class);
        if (vibrator == null || !vibrator.hasVibrator()) return;
        long time = (events & 1) != 0 ? 40 : 18;
        if (Build.VERSION.SDK_INT >= 26) vibrator.vibrate(VibrationEffect.createOneShot(time, VibrationEffect.DEFAULT_AMPLITUDE)); else vibrator.vibrate(time);
    }

    private void takeAwards() {
        List<String> ids = null;
        for (String id; (id = Engine.award()) != null;) { if (ids == null) ids = new ArrayList<>(); ids.add(id); }
        if (ids == null) return;
        List<String> titles = main.store.unlock(ids);
        if (titles.isEmpty() || !main.store.on("awards.popUps", true)) return;
        Engine.awardSound();
        main.runOnUiThread(() -> main.toast(titles));
    }

    /** The time at the end of each fight of a rush, beside that of the best run. */
    private void takeSplit(Run r) {
        if (r.battles == null || r.battles.length < 2 || Engine.dojoWon(r.deltarune) <= splits.size()) return;
        splits.add(seconds);
        if (splits.size() >= r.battles.length || !main.store.on("dojo.splits", true)) return;
        String heading = splits.size() + (r.endless != null ? "" : " of " + r.battles.length) + " won", text = Store.split(splits, r.isPractice() || r.shuffled ? null : main.store.bestSplits(r.title));
        main.runOnUiThread(() -> main.toast(heading, text, null));
    }

    private void finished() {
        Run r = run;
        String error = Engine.error();
        String result = null;
        if (r.battles != null) {
            int won = Engine.dojoWon(r.deltarune), tries = r.title == null ? 0 : main.store.tries(r.title);
            if (!r.isPractice()) main.pages.fought(won == r.battles.length ? hits == 0 ? 2 : 1 : 3, tries);
            if (won > splits.size()) splits.add(seconds);
            result = r.endless != null ? main.store.endless(won, r.endless, r.isPractice()) : main.store.finish(won, r.battles.length, seconds, hits, r.shuffled ? new ArrayList<>() : splits, r.title, r.isPractice());
            if (r.challenge != 0 && won == r.battles.length) {
                main.store.winChallenge(r.challenge, r.deltarune);
                result = (result == null ? "" : result + "\n") + "Challenge of the day: " + main.store.challengeSummary(r.challenge, r.deltarune);
            } else if (r.hits > 0 && hits >= r.hits) result = "That was hit number " + r.hits + "." + (result == null ? "" : "\n" + result);
            for (String title : main.store.checkDojo()) result = (result == null ? "" : result + "\n") + "Achievement: " + title;
        }
        leave(error.isEmpty() ? null : error, result);
    }

    private void leave(String error) { leave(error, null); }

    void leave(String error, String result) {
        active = false;
        Engine.stop();
        main.runOnUiThread(() -> main.left(error, result));
    }

    /** On the GL thread. The game goes on for a moment, without sound, for a fresh picture: the last one is gone once it was shown. */
    boolean photo(File file) {
        if (!Engine.isRunning()) return false;
        android.graphics.Rect p = picture;
        Engine.takePhoto(file.getPath());
        for (int i = 0; i < 30 && Engine.photoDone() == 0; i++) {
            Engine.beginFrame();
            Engine.step(p.width(), p.height(), 1 / 30f);
        }
        return Engine.photoDone() == 1;
    }

    /** On the GL thread, a little at a time: buttons, backgrounds, letters and a dog from the player's own UNDERTALE. */
    void makeLook(File data, File out, java.util.function.IntConsumer more) {
        main.music.stop();
        int target = Engine.resize(640, 480);
        if (Engine.lookStart(data.getPath(), main.store.scratch().getPath(), target, out.getPath())) lookOn(more); else more.accept(-1);
    }

    private void lookOn(java.util.function.IntConsumer more) {
        long end = System.nanoTime() + 30_000_000;
        int percent = 0;
        while (percent >= 0 && percent < 100 && System.nanoTime() < end) percent = Engine.isRunning() ? Engine.lookStep() : -1;
        if (percent < 0 || percent >= 100) Engine.stop();
        more.accept(percent);
        if (percent >= 0 && percent < 100) main.gl.queueEvent(() -> lookOn(more));
    }

    /** From the UI thread by queueEvent: the picture and sound rest while a menu is up. */
    void setActive(boolean on) {
        if (Engine.isRunning() && on != active) {
            if (on) applySettings(); else Engine.releaseKeys();
            Engine.audio(on);
        }
        active = on;
        fastOn = false;
        last = 0;
    }
}

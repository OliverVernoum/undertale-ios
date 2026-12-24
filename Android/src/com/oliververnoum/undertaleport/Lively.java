package com.oliververnoum.undertaleport;

import android.graphics.*;
import android.view.View;
import java.util.*;
import org.json.JSONObject;

/** What moves in the menus, as in Liveliness.swift: the start of a battle, who walks by, and the seasons. "Reduce flashing" and Android's own switch for animations turn it off. */
final class Lively extends View {
    private final MainActivity main;
    private final float dp;
    private final Paint paint = new Paint();
    private final Random random = new Random();

    Lively(MainActivity main) {
        super(main);
        this.main = main;
        dp = getResources().getDisplayMetrics().density;
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
        post(this::look);
    }

    static boolean calm(MainActivity main) { return main.store.on("calm") || android.os.Build.VERSION.SDK_INT >= 26 && !android.animation.ValueAnimator.areAnimatorsEnabled(); }

    @Override protected void onDraw(Canvas canvas) {
        if (start != null) drawStart(canvas);
        else if (walk != null) drawWalk(canvas);
    }

    // ===[ The heart blinks where it was, then falls into its place ]===

    private Runnable start;
    private long began;
    private PointF from;
    private RectF target; // of the heart, null = near the lower edge

    boolean isStarting() { return start != null; }

    void battle(boolean dark, PointF heart, RectF target, Runnable then) {
        if (start != null) return;
        if (calm(main)) { then.run(); return; }
        walk = null;
        start = then;
        from = heart;
        this.target = target;
        began = System.currentTimeMillis();
        main.music.hush();
        for (int i = 0; i < 3; i++) postDelayed(() -> main.music.speak(dark ? "1 snd_noise" : "0 snd_noise", 1), i * 167);
        postDelayed(() -> main.music.speak(dark ? "1 snd_weaponpull_fast" : "0 snd_battlefall", 1), 500);
        postDelayed(() -> {
            start = null;
            invalidate();
            if (main.front) then.run(); else main.music.update(); // the app was left meanwhile
        }, 1050);
        invalidate();
    }

    private void drawStart(Canvas canvas) {
        float time = (System.currentTimeMillis() - began) / 1000f, fall = Math.min(1, Math.max(0, (time - 0.5f) / 0.4f));
        canvas.drawColor(0xFF000000);
        if (time >= 0.5f || (int) (time * 10) % 2 == 0) {
            Bitmap heart = main.art.heart(main.store.soul() == -1 ? Art.rainbow() : main.store.soul(), false);
            float side = Math.max(1, Math.round(16 * dp / heart.getWidth())) * heart.getWidth();
            float x0 = from == null ? getWidth() / 2f : from.x, y0 = from == null ? getHeight() / 2f : from.y;
            if (target != null) side += (target.width() - side) * fall;
            float x1 = target == null ? getWidth() / 2f : target.centerX(), y1 = target == null ? getHeight() * 0.8f : target.centerY();
            float x = x0 * (1 - fall) + x1 * fall - side / 2, y = y0 * (1 - fall) + y1 * fall - side / 2;
            canvas.drawBitmap(heart, null, new RectF(x, y, x + side, y + side), paint);
        }
        postInvalidateOnAnimation();
    }

    // ===[ After a while without a touch somebody from the player's game walks along the lower edge ]===

    long touched = System.currentTimeMillis();
    int wait = 20_000;
    private List<Bitmap> walk;
    private double speed;
    private boolean toRight, facesRight;

    private void look() {
        postDelayed(this::look, 1000);
        if (walk != null || start != null || main.inGame || !main.front || main.isBusy() || System.currentTimeMillis() - touched < wait || calm(main)) return;
        boolean rare = random.nextInt(66) == 0;
        List<JSONObject> ready = new ArrayList<>();
        for (int i = 0; i < main.store.walkers.length(); i++) {
            JSONObject walker = main.store.walkers.optJSONObject(i);
            if (walker.optString("game").equals(main.deltarune ? "deltarune" : "undertale") && walker.optBoolean("rare") == rare && main.pictures.get("walk_" + walker.optString("id") + "_0") != null) ready.add(walker);
        }
        if (ready.isEmpty()) return;
        JSONObject next = ready.get(random.nextInt(ready.size()));
        walk = new ArrayList<>();
        for (int i = 0; i < next.optInt("frames"); i++) {
            Bitmap picture = main.pictures.get("walk_" + next.optString("id") + "_" + i);
            if (picture != null) walk.add(picture);
        }
        speed = next.optDouble("speed") * dp;
        toRight = random.nextBoolean();
        facesRight = next.optBoolean("right");
        org.json.JSONArray clips = next.optJSONArray("clips");
        if (clips != null) main.music.speak(clips.optString(random.nextInt(clips.length())), 1);
        began = System.currentTimeMillis();
        invalidate();
    }

    private void drawWalk(Canvas canvas) {
        double time = (System.currentTimeMillis() - began) / 1000.0;
        Bitmap picture = walk.get((int) (time * 6) % walk.size());
        float side = picture.getWidth() * Math.max(1, Math.round(2 * dp)), way = (float) (time * speed) - side;
        if (way > getWidth() || main.inGame) {
            walk = null;
            touched = System.currentTimeMillis();
            return;
        }
        float x = toRight ? way : getWidth() - side - way, y = getHeight() - side;
        canvas.save();
        if (toRight != facesRight) canvas.scale(-1, 1, x + side / 2, 0);
        canvas.drawBitmap(picture, null, new RectF(x, y, x + side, y + side), paint);
        canvas.restore();
        postInvalidateDelayed(33);
    }

    // ===[ Snow, petals, confetti or bats, for a few days of the year ]===

    private static final String[][] BAT = {
        { "#.......#", "##.#.#.##", "#########", "..#####..", "....#...." }, { "...#.#...", "..#####..", ".#######.", "##.###.##", "#...#...#" } };

    private static int[] colours(String season) {
        switch (season) {
            case "snow": return new int[] { 0xFFFFFF };
            case "petals": return new int[] { 0xFFD640, 0xFFEE90 };
            case "blossom": return new int[] { 0xFF7898, 0xFFB4C8 };
            case "bats": return new int[] { 0xA070E0 };
            default: return new int[] { 0xF01838, 0xFF8C1E, 0xFFE040, 0x30D050, 0x40D8F0, 0x3C6CFF, 0xD050E0 }; // the seven kinds of soul
        }
    }

    static void weather(Canvas canvas, String season, int width, int height, float dp) {
        Paint paint = new Paint();
        int[] colours = colours(season);
        double time = System.currentTimeMillis() % 100000000 / 1000.0, h = height / dp, w = width / dp;
        if (season.equals("bats")) {
            for (int i = 0; i < 8; i++) {
                double x = (time * (30 + i * 11 % 25) + i * 131) % (w + 60) - 30, y = h * (0.08 + i * 37 % 80 / 100.0) + Math.sin(time * 1.5 + i) * 18;
                paint.setColor(0xC0000000 | colours[i % colours.length]);
                String[] bat = BAT[(int) (time * 5 + i) % 2];
                for (int row = 0; row < bat.length; row++) for (int column = 0; column < bat[row].length(); column++)
                    if (bat[row].charAt(column) == '#') square(canvas, paint, x + column * 3, y + row * 3, 3, 3, dp);
            }
            return;
        }
        boolean snow = season.equals("snow");
        for (int i = 0; i < 45; i++) {
            double y = (time * (18 + i * 7 % 23) + i * 97) % (h + 12) - 12, x = i * 61 % 100 / 100.0 * w + Math.sin(time * 0.6 + i) * 12;
            boolean turned = !snow && (int) (time * 3 + i) % 2 == 0;
            int side = i % 3 == 0 ? 6 : 3;
            paint.setColor(0xC0000000 | colours[i % colours.length]);
            square(canvas, paint, x, y, snow ? side : turned ? 6 : 3, snow ? side : turned ? 3 : 6, dp);
        }
    }

    /** On a grid, as pixel art moves. */
    private static void square(Canvas canvas, Paint paint, double x, double y, int w, int h, float dp) {
        float px = Math.round(x / 3) * 3 * dp, py = Math.round(y / 3) * 3 * dp;
        canvas.drawRect(px, py, px + w * dp, py + h * dp, paint);
    }
}

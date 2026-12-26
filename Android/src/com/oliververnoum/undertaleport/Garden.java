package com.oliververnoum.undertaleport;

import android.graphics.*;
import android.graphics.drawable.GradientDrawable;
import android.view.*;
import android.widget.*;
import java.util.Locale;
import java.util.function.Consumer;
import org.json.JSONObject;

/** GardenStage in GardenView.swift: Flowery's tree and a field of blossoms, with everybody standing in it. Measured in the game's pixels, 320 wide. */
final class Garden extends FrameLayout {
    static final String[] FLOWERS = { "green", "yellow", "flowery", "blue", "aqua", "orange", "seth", "pink" };
    private static final int WIDTH = 320, HEIGHT = 276;
    private static final int[][] FEET = { { 58, 176 }, { 126, 176 }, { 194, 176 }, { 262, 176 }, { 42, 252 }, { 121, 252 }, { 199, 252 }, { 278, 252 } };

    private final MainActivity main;
    private final Paint paint = new Paint();
    private final Bitmap[][] pictures = new Bitmap[FLOWERS.length][];
    private final Bitmap[] scenery;
    /** Who hops. */
    String speaker;
    /** They were watered: everybody does. */
    boolean happy;
    /** Watered in a row: so many blossoms at the front. */
    int days;
    private final String sky = Surprises.sky(java.util.Calendar.getInstance().get(java.util.Calendar.HOUR_OF_DAY));
    private final float dp;

    Garden(MainActivity main, Page page, String visited, JSONObject met, Consumer<String> visit) {
        super(main);
        this.main = main;
        speaker = visited;
        dp = getResources().getDisplayMetrics().density;
        int[] colours = sky.equals("day") ? new int[] { 0xFF4A90D8, 0xFFC4E4F8 } : sky.equals("dusk") ? new int[] { 0xFF3B1A4A, 0xFFF08A5A } : new int[] { 0xFF05040F, 0xFF241C4C };
        setBackground(new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM, new int[] { colours[0], colours[1], colours[1] }));
        scenery = new Bitmap[] { picture("flowery", "scenery", 0), picture("flowery", "scenery", 1) };
        for (int i = 0; i < FLOWERS.length; i++) {
            String name = FLOWERS[i], shown = name.substring(0, 1).toUpperCase(Locale.ROOT) + name.substring(1);
            pictures[i] = main.pictures.face(host(name).optJSONArray("stand").optString(0));
            TextView place = page.label(shown, 13, name.equals(visited) ? Art.YELLOW : met.has(name) ? Art.WHITE : Art.GREY);
            place.setGravity(Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
            place.setTag("above"); // the heart is over it
            page.stop(place, shown, () -> visit.accept(name));
            addView(place);
        }
    }

    private JSONObject host(String name) { return main.store.hosts.optJSONObject("garden." + name); }

    private Bitmap picture(String name, String kind, int i) {
        Bitmap[] found = main.pictures.face(host(name).optJSONArray(kind).optString(i));
        return found.length > 0 ? found[0] : null;
    }

    /** Whole pixels of the screen for each of the picture. */
    private int unit() { return Math.max(1, getWidth() / WIDTH); }

    @Override protected void onMeasure(int width, int height) {
        int w = MeasureSpec.getSize(width), h = w * HEIGHT / WIDTH;
        setMeasuredDimension(w, h);
        int unit = Math.max(1, w / WIDTH);
        for (int i = 0; i < getChildCount(); i++) getChildAt(i).measure(MeasureSpec.makeMeasureSpec(76 * unit, MeasureSpec.EXACTLY), MeasureSpec.makeMeasureSpec(74 * unit, MeasureSpec.EXACTLY));
    }

    @Override protected void onLayout(boolean changed, int l, int t, int r, int b) {
        int unit = unit(), left = (getWidth() - WIDTH * unit) / 2;
        for (int i = 0; i < getChildCount(); i++) {
            int x = left + (FEET[i][0] - 38) * unit, y = (FEET[i][1] + 14 - 74) * unit;
            getChildAt(i).layout(x, y, x + 76 * unit, y + 74 * unit);
        }
    }

    @Override protected void dispatchDraw(Canvas canvas) {
        int unit = unit(), left = (getWidth() - WIDTH * unit) / 2;
        boolean calm = Lively.calm(main);
        long beat = System.currentTimeMillis() / 500;
        if (sky.equals("night")) for (int i = 0; i < 90; i++) { // stars, some of which twinkle
            paint.setColor(i % 5 == beat % 5 && !calm ? 0x60FFFFFF : 0xC0FFFFFF);
            int x = (i * i * 53 + i * 71) % 320 * getWidth() / 320, y = (i * i * 29 + i * 17) % 150 * unit;
            canvas.drawRect(x, y, x + unit, y + unit, paint);
        }
        draw(canvas, scenery[0], left + 160 * unit, 172 * unit, unit);
        for (int i = -1; i < 2; i++) draw(canvas, scenery[1], left + (160 + i * 320) * unit, 318 * unit, unit);
        if (!sky.equals("day")) canvas.drawColor(sky.equals("dusk") ? 0x24F08A5A : 0x60080622);
        for (int i = 0; i < FLOWERS.length; i++) if (pictures[i].length > 0) // whoever is visited hops
            draw(canvas, pictures[i][(int) (beat % pictures[i].length)], left + FEET[i][0] * unit, (FEET[i][1] - ((happy || FLOWERS[i].equals(speaker)) && beat % 2 == 0 && !calm ? 3 : 0)) * unit, unit);
        for (int i = 0; i < days; i++) { // a cross of petals around a white middle
            float x = left + (160 + (i - (days - 1) / 2f) * 14) * unit, y = 266 * unit;
            paint.setColor(i == 6 ? Art.YELLOW : 0xFFFF7898);
            canvas.drawRect(x - 3 * unit, y - unit, x + 3 * unit, y + unit, paint);
            canvas.drawRect(x - unit, y - 3 * unit, x + unit, y + 3 * unit, paint);
            paint.setColor(Art.WHITE);
            canvas.drawRect(x - unit, y - unit, x + unit, y + unit, paint);
        }
        super.dispatchDraw(canvas); // their names
        if (!calm) Lively.weather(canvas, "blossom", getWidth(), getHeight(), dp);
        paint.setColor(Art.WHITE);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(3 * dp);
        canvas.drawRect(1.5f * dp, 1.5f * dp, getWidth() - 1.5f * dp, getHeight() - 1.5f * dp, paint);
        paint.setStyle(Paint.Style.FILL);
        postInvalidateDelayed(calm ? 500 : 66);
    }

    private void draw(Canvas canvas, Bitmap picture, int x, int feet, int unit) {
        if (picture == null) return;
        int side = picture.getWidth() * unit;
        canvas.drawBitmap(picture, null, new Rect(x - side / 2, feet - side, x - side / 2 + side, feet), paint);
    }
}

package com.oliververnoum.undertaleport;

import android.graphics.*;
import android.view.*;
import android.widget.*;
import java.util.function.*;

/** One page of the menus: a title, and white boxes with orange buttons. The heart is at the button that is focused or was touched last. */
final class Page extends FrameLayout {
    private final MainActivity main;
    private final float dp;
    private final LinearLayout column;
    final ScrollView scroll;
    private LinearLayout box;
    private View heartAt;
    private final String scene;
    private final Paint paint = new Paint();
    View first;
    private int taps;

    Page(MainActivity main, String title, String scene, boolean see) {
        super(main);
        this.main = main;
        this.scene = see ? null : main.store.worn("backdrop").optString("value").isEmpty() ? scene : main.store.worn("backdrop").optString("value");
        dp = getResources().getDisplayMetrics().density;
        setWillNotDraw(false);
        setBackgroundColor(see ? 0xC0000000 : 0xFF000000);
        scroll = new ScrollView(main);
        scroll.setFillViewport(true);
        scroll.setVerticalScrollBarEnabled(false);
        scroll.setClipToPadding(false);
        addView(scroll, new LayoutParams(-1, -1));
        FrameLayout middle = new FrameLayout(main);
        column = new LinearLayout(main);
        column.setOrientation(LinearLayout.VERTICAL);
        int width = (int) Math.min(main.screenWidth() - px(24), px(440));
        middle.addView(column, new LayoutParams(width, -2, Gravity.CENTER));
        middle.setPadding(0, px(28), 0, px(28));
        scroll.addView(middle, new ScrollView.LayoutParams(-1, -2));
        TextView heading = label(title, 34, Art.WHITE);
        heading.setTypeface(main.art.titleFont);
        heading.setGravity(Gravity.CENTER);
        heading.setPadding(0, 0, 0, px(14));
        heading.setOnClickListener(v -> { main.music.blip(0); if (++taps == 10) main.found("ut_tapper"); });
        heading.setFocusable(false);
        column.addView(heading);
    }

    int px(float value) { return Math.round(value * dp); }

    TextView label(String text, float size, int colour) {
        TextView view = new TextView(main);
        view.setText(text);
        view.setTextColor(colour);
        view.setTypeface(main.art.font);
        view.setTextSize(size);
        view.setIncludeFontPadding(false);
        return view;
    }

    // ===[ Building it ]===

    Page box(String header) {
        if (header != null) {
            TextView view = label(header, 18, Art.WHITE);
            view.setPadding(px(4), px(10), 0, px(6));
            column.addView(view);
        }
        box = new LinearLayout(main);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setPadding(px(12), px(8), px(12), px(8));
        box.setBackground(new Frame(Art.WHITE, 0xFF000000));
        LinearLayout.LayoutParams layout = new LinearLayout.LayoutParams(-1, -2);
        layout.topMargin = px(4);
        column.addView(box, layout);
        return this;
    }

    Page note(String text) {
        TextView view = label(text, 14, Art.GREY);
        view.setPadding(px(6), px(6), px(6), px(6));
        view.setBackgroundColor(0x90000000);
        column.addView(view);
        return this;
    }

    Page text(String text, int colour) {
        TextView view = label(text, 18, colour);
        view.setPadding(px(6), px(6), px(6), px(6));
        box.addView(view);
        return this;
    }

    /** An orange button on its own line. */
    TextView button(String title, String detail, Runnable action) { return row(title, detail, null, true, false, action); }

    /** A line of a list; `mark` at its right. Yellow when it is the chosen one. */
    TextView line(String title, String detail, String mark, boolean chosen, Runnable action) { return row(title, detail, mark, false, chosen, action); }

    private TextView row(String title, String detail, String mark, boolean boxed, boolean chosen, Runnable action) {
        FrameLayout row = new FrameLayout(main) {
            @Override public void setPressed(boolean pressed) { super.setPressed(pressed); invalidate(); }
        };
        LinearLayout words = new LinearLayout(main);
        words.setOrientation(LinearLayout.VERTICAL);
        TextView name = label(title, 20, boxed ? Art.ORANGE : chosen ? Art.YELLOW : Art.WHITE);
        words.addView(name);
        if (detail != null) words.addView(label(detail, 14, Art.GREY));
        if (boxed) for (int i = 0; i < words.getChildCount(); i++) ((TextView) words.getChildAt(i)).setGravity(Gravity.CENTER);
        LayoutParams layout = new LayoutParams(-1, -2, Gravity.CENTER_VERTICAL);
        layout.rightMargin = mark != null ? px(mark.length() > 3 ? 104 : 44) : 0;
        row.addView(words, layout);
        TextView right = null;
        if (mark != null) {
            right = label(mark, 15, chosen ? Art.YELLOW : Art.WHITE);
            row.addView(right, new LayoutParams(-2, -2, Gravity.CENTER_VERTICAL | Gravity.RIGHT));
        }
        row.setPadding(px(boxed ? 10 : 6), px(boxed ? 11 : 9), px(10), px(boxed ? 11 : 9));
        if (boxed) row.setBackground(new Frame(Art.ORANGE, 0xFF000000));
        row.setFocusable(true);
        if (android.os.Build.VERSION.SDK_INT >= 26) row.setDefaultFocusHighlightEnabled(false); // the heart shows it
        row.setClickable(true);
        row.setContentDescription(title + (detail != null ? ", " + detail : "") + (mark != null ? ", " + mark : ""));
        row.setOnFocusChangeListener((view, focused) -> { if (focused) { if (heartAt != null && heartAt != view) main.music.blip(0); point(view); } });
        row.setOnClickListener(view -> { point(view); main.music.blip(1); action.run(); });
        LinearLayout.LayoutParams outer = new LinearLayout.LayoutParams(-1, -2);
        outer.leftMargin = px(24);
        outer.topMargin = outer.bottomMargin = px(boxed ? 4 : 0);
        box.addView(row, outer);
        if (first == null) { first = row; heartAt = row; }
        return right;
    }

    Page toggle(String title, String note, String key, boolean otherwise, Runnable after) {
        TextView[] state = new TextView[1];
        state[0] = line(title, note, main.store.on(key, otherwise) ? "[ON]" : "[OFF]", false, () -> {
            boolean on = !main.store.on(key, otherwise);
            main.store.set(key, on);
            state[0].setText(on ? "[ON]" : "[OFF]");
            main.settingsChanged();
            if (after != null) after.run();
        });
        return this;
    }

    /** Opens a list of its own; `values` belong to `names`. */
    Page pick(String title, String key, int otherwise, int[] values, String[] names) {
        int now = main.store.number(key, otherwise);
        String name = "";
        for (int i = 0; i < values.length; i++) if (values[i] == now) name = names[i];
        line(title, name, ">", false, () -> main.open(() -> {
            Page list = new Page(main, title.toUpperCase(), "cave", false).box(null);
            for (int i = 0; i < values.length; i++) {
                int value = values[i];
                boolean chosen = main.store.number(key, otherwise) == value;
                list.line(names[i], null, chosen ? "*" : null, chosen, () -> { main.store.set(key, value); main.settingsChanged(); main.back(); });
            }
            return list.end("Back");
        }));
        return this;
    }

    Page slider(String title, String key, int otherwise, int from, int to) {
        TextView name = label(title + "  " + main.store.number(key, otherwise) + "%", 18, Art.WHITE);
        name.setPadding(px(30), px(8), 0, 0);
        box.addView(name);
        SeekBar bar = new SeekBar(main);
        bar.setMax(to - from);
        bar.setKeyProgressIncrement(5);
        bar.setProgress(main.store.number(key, otherwise) - from);
        bar.setPadding(px(34), px(10), px(14), px(10));
        bar.setContentDescription(title);
        bar.setOnFocusChangeListener((view, focused) -> { if (focused) { main.music.blip(0); point(view); } });
        bar.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar b, int value, boolean byUser) {
                name.setText(title + "  " + (value + from) + "%");
                main.store.set(key, value + from);
                main.settingsChanged();
            }
            @Override public void onStartTrackingTouch(SeekBar b) {}
            @Override public void onStopTrackingTouch(SeekBar b) {}
        });
        box.addView(bar);
        return this;
    }

    Page end(String back) {
        if (back != null) { box(null); button(back, null, main::back); }
        return this;
    }

    // ===[ Behind it ]===

    private void point(View view) { heartAt = view; invalidate(); }

    @Override protected void dispatchDraw(Canvas canvas) {
        if (scene != null) drawScene(canvas);
        boolean snow = scene != null && Surprises.snows() && !main.store.on("calm");
        if (snow) Surprises.snow(canvas, getWidth(), getHeight(), dp);
        super.dispatchDraw(canvas);
        boolean rainbow = main.store.soul() == -1;
        if (heartAt != null && heartAt.isAttachedToWindow()) {
            int[] at = new int[2], own = new int[2];
            heartAt.getLocationInWindow(at);
            getLocationInWindow(own);
            Bitmap heart = main.art.heart(rainbow ? Art.rainbow() : main.store.soul());
            float d = Math.max(1, Math.round(16 * dp / heart.getWidth())) * heart.getWidth();
            float x = at[0] - own[0] - px(heartAt instanceof SeekBar ? 0 : 22), y = at[1] - own[1] + (heartAt.getHeight() - d) / 2f;
            paint.setFilterBitmap(false);
            canvas.drawBitmap(heart, null, new RectF(x, y, x + d, y + d), paint);
        }
        if (snow || rainbow) postInvalidateDelayed(66);
        else if (scrollMoved()) invalidate();
    }

    private int lastScroll;
    private boolean scrollMoved() {
        boolean moved = lastScroll != scroll.getScrollY();
        lastScroll = scroll.getScrollY();
        return moved;
    }

    private void drawScene(Canvas canvas) {
        boolean wall = scene.startsWith("wall");
        Bitmap picture = scene.equals("black") ? null : wall ? main.art.get("wall", Integer.parseInt(scene.substring(4))) : main.art.get("scene_" + scene, 0);
        if (picture == null) return;
        paint.setFilterBitmap(false);
        if (wall) {
            float unit = Math.max(1, Math.round(2 * dp));
            for (float y = 0; y < getHeight(); y += picture.getHeight() * unit) for (float x = 0; x < getWidth(); x += picture.getWidth() * unit)
                canvas.drawBitmap(picture, null, new RectF(x, y, x + picture.getWidth() * unit, y + picture.getHeight() * unit), paint);
        } else {
            float unit = Math.max((float) getWidth() / picture.getWidth(), (float) getHeight() / picture.getHeight());
            float w = picture.getWidth() * unit, h = picture.getHeight() * unit, x = (getWidth() - w) / 2, y = (getHeight() - h) / 2;
            canvas.drawBitmap(picture, null, new RectF(x, y, x + w, y + h), paint);
        }
        canvas.drawColor(wall ? 0x66000000 : 0x40000000);
    }

    /** A thick line around a black middle. */
    final class Frame extends android.graphics.drawable.Drawable {
        private final Paint line = new Paint();
        private final int colour, inside;
        Frame(int colour, int inside) { this.colour = colour; this.inside = inside; }
        @Override public void draw(Canvas canvas) {
            Rect b = getBounds();
            int t = px(3);
            line.setColor(colour);
            canvas.drawRect(b, line);
            line.setColor(inside);
            canvas.drawRect(b.left + t, b.top + t, b.right - t, b.bottom - t, line);
        }
        @Override public void setAlpha(int alpha) {}
        @Override public void setColorFilter(ColorFilter filter) {}
        @Override public int getOpacity() { return PixelFormat.OPAQUE; }
    }
}

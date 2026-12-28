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
    private final java.util.ArrayList<View> stops = new java.util.ArrayList<>();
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
        // A television: wider, and clear of the outer 5% that some do not show (48 and 27 of 960x540 dp)
        int width = (int) Math.min(main.screenWidth() - px(main.tv ? 96 : 24), px(main.tv ? 640 : 440));
        middle.addView(column, new LayoutParams(width, -2, Gravity.CENTER));
        middle.setPadding(0, px(main.tv ? 32 : 28), 0, px(main.tv ? 32 : 28));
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

    /** On a television the heart alone is too small to find: a yellow frame around what has the focus. */
    private void ring(View view) {
        if (!main.tv) return;
        android.graphics.drawable.GradientDrawable frame = new android.graphics.drawable.GradientDrawable();
        frame.setStroke(px(3), Art.YELLOW);
        frame.setColor(0x30FFFF00);
        android.graphics.drawable.StateListDrawable states = new android.graphics.drawable.StateListDrawable();
        states.addState(new int[] { android.R.attr.state_focused }, frame);
        view.setForeground(states);
    }

    private boolean pairs;
    private LinearLayout pair;

    /** The buttons that follow stand two beside each other on a television, so that the page fits on it. */
    Page twoColumns() { pairs = main.tv; pair = null; return this; }

    TextView label(String text, float size, int colour) {
        TextView view = new TextView(main);
        view.setText(text);
        view.setTextColor(colour);
        view.setTypeface(main.art.font);
        view.setTextSize(main.tv ? size * 1.25f : size); // read from three metres
        view.setIncludeFontPadding(false);
        return view;
    }

    // ===[ Building it ]===

    Page box(String header) {
        pairs = false;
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

    /** To be typed on another device, from across the room. */
    Page big(String text) {
        TextView view = status(text);
        view.setTextSize(36);
        view.setTextColor(Art.YELLOW);
        return this;
    }

    /** A line that changes while it is shown. */
    TextView status(String text) {
        text(text, Art.GREY);
        return (TextView) box.getChildAt(box.getChildCount() - 1);
    }

    /** One save as the games show it when they ask whether to save, see Saves.summaries. */
    Page save(String[] save) {
        box(null);
        LinearLayout all = new LinearLayout(main), top = new LinearLayout(main);
        all.setOrientation(LinearLayout.VERTICAL);
        for (int i = 1; i < 4; i++) {
            TextView word = label(save[i], 20, Art.WHITE);
            word.setSingleLine();
            word.setGravity(i == 1 ? Gravity.LEFT : i == 2 ? Gravity.CENTER : Gravity.RIGHT);
            top.addView(word, new LinearLayout.LayoutParams(0, -2, 1));
        }
        all.addView(top);
        if (!save[4].isEmpty()) {
            TextView place = label(save[4], 20, Art.WHITE);
            place.setPadding(0, px(10), 0, 0);
            all.addView(place);
        }
        TextView more = label(save[0] + (save[5].isEmpty() ? "" : ", " + save[5]), 14, Art.GREY);
        more.setPadding(0, px(10), 0, 0);
        all.addView(more);
        all.setPadding(px(8), px(8), px(8), px(8));
        all.setFocusable(true); // so that keys can scroll here
        ring(all);
        if (android.os.Build.VERSION.SDK_INT >= 26) all.setDefaultFocusHighlightEnabled(false);
        all.setOnFocusChangeListener((view, focused) -> { if (focused) { main.music.blip(0); point(view); } });
        LinearLayout.LayoutParams at = new LinearLayout.LayoutParams(-1, -2);
        at.leftMargin = px(24);
        box.addView(all, at);
        stops.add(all);
        return this;
    }

    /** An orange button on its own line. */
    TextView button(String title, String detail, Runnable action) { return row(title, detail, null, true, false, action); }

    TextView button(String title, String icon, String detail, Runnable action) {
        TextView view = row(title, detail, null, true, false, action);
        Bitmap picture = main.art.icon(icon, Art.ORANGE);
        if (picture == null) return view;
        FrameLayout row = lastRow;
        LayoutParams at = new LayoutParams(px(26), px(26), Gravity.CENTER_VERTICAL | Gravity.LEFT);
        at.leftMargin = px(4);
        row.addView(new Pixels(picture, false), at);
        if (main.tv) { // half as wide there: the words keep clear of the picture
            LayoutParams words = (LayoutParams) row.getChildAt(0).getLayoutParams();
            words.leftMargin = words.rightMargin = px(30);
        }
        return view;
    }

    /** The first one of a page, larger and with more to say. */
    void roomy(String title, String icon, String detail, Runnable action) {
        button(title, icon, detail, action);
        LinearLayout words = (LinearLayout) lastRow.getChildAt(0);
        ((TextView) words.getChildAt(0)).setTextSize(main.tv ? 30 : 26);
        if (detail != null) { ((TextView) words.getChildAt(1)).setTextColor(Art.WHITE); ((TextView) words.getChildAt(1)).setTextSize(main.tv ? 20 : 16); }
        lastRow.setMinimumHeight(px(92));
        over = lastRow;
    }

    /** The wide button over the tiles: down from it goes to the left one. */
    private View over;

    /** The small buttons that follow have their picture over the words and stand two beside each other. */
    Page tiles() { pairs = true; pair = null; return this; }

    void tile(String title, String icon, String mark, Runnable action) {
        if (main.tv) button(title, icon, mark, action); // three rows of pictures over words are too high there
        else row(title, null, null, true, false, action);
        FrameLayout row = lastRow;
        if (over != null) { row.setId(View.generateViewId()); over.setNextFocusDownId(row.getId()); over = null; }
        if (main.tv) return;
        row.setPadding(px(6), px(8), px(6), px(8));
        row.setMinimumHeight(px(68));
        TextView name = (TextView) ((LinearLayout) row.getChildAt(0)).getChildAt(0);
        name.setTextSize(main.tv ? 20 : 16);
        name.setSingleLine();
        Bitmap picture = main.art.icon(icon, Art.ORANGE);
        if (picture != null) {
            ((LayoutParams) row.getChildAt(0).getLayoutParams()).gravity = Gravity.BOTTOM;
            row.addView(new Pixels(picture, false), new LayoutParams(px(24), px(24), Gravity.TOP | Gravity.CENTER_HORIZONTAL));
        }
        if (mark == null) return;
        row.addView(label(mark, 13, Art.YELLOW), new LayoutParams(-2, -2, Gravity.TOP | Gravity.RIGHT));
        row.setContentDescription(title + ", " + mark);
    }

    /** How far something is. */
    Page bar(int part, int whole) {
        View bar = new View(main) {
            @Override protected void onDraw(Canvas canvas) {
                paint.setColor(0xFF404040);
                canvas.drawRect(0, 0, getWidth(), getHeight(), paint);
                paint.setColor(Art.YELLOW);
                canvas.drawRect(0, 0, getWidth() * (float) part / Math.max(1, whole), getHeight(), paint);
            }
        };
        LinearLayout.LayoutParams at = new LinearLayout.LayoutParams(-1, px(8));
        at.setMargins(px(6), px(4), px(6), px(8));
        box.addView(bar, at);
        return this;
    }

    /** Names and numbers beside each other, as one place of the heart. */
    Page card(java.util.List<String[]> lines) {
        LinearLayout all = new LinearLayout(main);
        all.setOrientation(LinearLayout.VERTICAL);
        StringBuilder spoken = new StringBuilder();
        for (String[] one : lines) {
            LinearLayout line = new LinearLayout(main);
            line.setPadding(0, px(5), 0, px(5));
            line.addView(label(one[0], 18, Art.WHITE), new LinearLayout.LayoutParams(0, -2, 1));
            line.addView(label(one[1], 18, Art.YELLOW));
            all.addView(line);
            spoken.append(one[0]).append(", ").append(one[1]).append(". ");
        }
        all.setPadding(px(6), px(4), px(6), px(4));
        LinearLayout.LayoutParams at = new LinearLayout.LayoutParams(-1, -2);
        at.leftMargin = px(24);
        box.addView(all, at);
        stop(all, spoken.toString(), () -> {});
        return this;
    }

    /** For the next box that talks: its line was there before the page was built again. */
    boolean instant;
    /** When the player goes on from here. */
    Runnable left = () -> {};

    /** Letters that come one by one, with whoever says a line (one picture, or some that take turns) or null, and with the voice, font and colour of its speaker (from hosts.json), or null for the menus' own. `clips`: a whole sentence for a line, "" = none. `tapped` gets what is there and gives the next, null = leave it. */
    Page typed(java.util.function.Function<String, Bitmap[]> speaker, java.util.function.UnaryOperator<String> clips, String text, java.util.function.Function<String, org.json.JSONObject> speakers, java.util.function.UnaryOperator<String> tapped) {
        TextView[] view = new TextView[1];
        float[] size = new float[1];
        // On a television nobody taps
        java.util.function.UnaryOperator<String> seen = line -> main.tv ? line.replaceAll("\\btapped\\b", "poked").replaceAll("\\btap\\b", "poke") : line;
        String[] now = { text };
        View[] row = new View[1];
        Pixels[] head = new Pixels[1];
        boolean[] typing = new boolean[1], hurried = new boolean[1], there = { instant };
        instant = false;
        Runnable type = () -> {
            String line = now[0];
            org.json.JSONObject by = speakers.apply(line);
            String clip = clips.apply(line), voice = by == null ? "0 SND_TXT1" : by.optString("voice"), own = by == null ? "" : by.optString("font");
            Typeface letter = own.equals("papyrus") ? main.art.papyrus : own.equals("sans") ? main.art.sans : null;
            view[0].setTypeface(letter == null ? main.art.font : letter);
            view[0].setTextSize(android.util.TypedValue.COMPLEX_UNIT_PX, size[0] * (letter != null && own.equals("papyrus") ? 0.75f : 1)); // he writes large
            view[0].setTextColor(by != null && by.has("colour") ? Color.parseColor(by.optString("colour")) : Art.WHITE);
            boolean whole = there[0];
            there[0] = false;
            typing[0] = !whole;
            hurried[0] = false;
            if (!clip.isEmpty() && !whole) main.music.speak(clip, 1);
            Bitmap[] face = speaker == null ? new Bitmap[0] : speaker.apply(line);
            String shownLine = seen.apply(line);
            row[0].setContentDescription(shownLine);
            android.text.SpannableString letters = new android.text.SpannableString(shownLine);
            android.text.style.ForegroundColorSpan none = new android.text.style.ForegroundColorSpan(0);
            view[0].post(new Runnable() { // the hidden rest keeps the box from growing
                private int shown = whole ? shownLine.length() : 0;
                @Override public void run() {
                    if (line != now[0]) return; // another one began
                    if (hurried[0]) shown = shownLine.length();
                    letters.removeSpan(none);
                    if (shown < shownLine.length()) letters.setSpan(none, shown, shownLine.length(), 0);
                    view[0].setText(letters);
                    if (face.length > 0 && shown % 3 == 0 || face.length > 0 && shown == shownLine.length()) head[0].show(face[shown == shownLine.length() ? 0 : shown / 3 % face.length]);
                    if (clip.isEmpty() && !hurried[0] && shown < shownLine.length() && shown % 2 == 1 && Character.isLetter(shownLine.charAt(shown - 1)) && view[0].isAttachedToWindow()) main.music.speak(voice, 0.6f);
                    typing[0] = shown < shownLine.length();
                    // A breath after a sentence, a short one after a comma
                    char last = shown > 0 ? shownLine.charAt(shown - 1) : ' ';
                    boolean ends = typing[0] && " \n".indexOf(shownLine.charAt(shown)) >= 0;
                    if (shown++ < shownLine.length() && (shown == 1 || view[0].isAttachedToWindow())) view[0].postDelayed(this, ends && ".?!".indexOf(last) >= 0 ? 260 : ends && last == ',' ? 140 : 45);
                }
            });
        };
        row(seen.apply(text), null, null, false, false, () -> {
            if (typing[0]) { hurried[0] = true; return; } // the first tap shows the rest
            String next = tapped.apply(now[0]);
            if (next == null) return;
            now[0] = next;
            type.run();
        });
        FrameLayout whole = lastRow;
        row[0] = whole;
        view[0] = (TextView) ((LinearLayout) whole.getChildAt(0)).getChildAt(0);
        size[0] = view[0].getTextSize();
        if (speaker != null) {
            Bitmap first = speaker.apply(text)[0];
            head[0] = new Pixels(first, false);
            ((LayoutParams) whole.getChildAt(0).getLayoutParams()).leftMargin = px(80);
            whole.setMinimumHeight(px(88));
            int side = Math.max(1, px(72) / first.getWidth()) * first.getWidth(); // whole pixels stay square
            LayoutParams at = new LayoutParams(side, side, Gravity.CENTER_VERTICAL | Gravity.LEFT);
            at.leftMargin = (px(72) - side) / 2;
            whole.addView(head[0], at);
        }
        type.run();
        return this;
    }

    /** Asleep; it leaves when it is woken. */
    Page dog(Runnable gone) {
        Bitmap[] frames = { main.art.get("dog1", 0), main.art.get("dog2", 0), main.art.get("dog3", 0) };
        if (frames[0] == null || frames[1] == null || frames[2] == null) return this;
        Pixels dog = new Pixels(frames[0], false);
        dog.setContentDescription("A sleeping dog");
        dog.setFocusable(true);
        ring(dog);
        if (android.os.Build.VERSION.SDK_INT >= 26) dog.setDefaultFocusHighlightEnabled(false);
        boolean[] awake = new boolean[1];
        dog.postDelayed(new Runnable() {
            private int frame;
            @Override public void run() {
                if (awake[0]) return;
                dog.show(frames[frame ^= 1]);
                if (dog.isAttachedToWindow()) dog.postDelayed(this, 700);
            }
        }, 700);
        dog.setOnFocusChangeListener((view, focused) -> { if (focused) { main.music.blip(0); point(view); } });
        dog.setOnClickListener(view -> {
            if (awake[0]) return;
            awake[0] = true;
            main.music.blip(1);
            dog.show(frames[2]);
            dog.postDelayed(() -> { dog.setVisibility(GONE); gone.run(); }, 1200);
        });
        LinearLayout.LayoutParams at = new LinearLayout.LayoutParams(px(87), px(45));
        at.gravity = Gravity.CENTER_HORIZONTAL;
        at.topMargin = px(14);
        column.addView(dog, at);
        return this;
    }

    Page picture(Bitmap picture, String spoken) {
        Pixels view = new Pixels(picture, true);
        view.setContentDescription(spoken);
        column.addView(view, new LinearLayout.LayoutParams(-1, -2));
        return this;
    }

    /** Something of its own, as wide as the page. */
    void add(View view) { column.addView(view, new LinearLayout.LayoutParams(-1, -2)); }

    /** Makes a view one of the places of the heart. */
    void stop(View view, String spoken, Runnable action) {
        view.setFocusable(true);
        ring(view);
        view.setContentDescription(spoken);
        if (android.os.Build.VERSION.SDK_INT >= 26) view.setDefaultFocusHighlightEnabled(false);
        view.setOnFocusChangeListener((v, focused) -> { if (focused) { main.music.blip(0); point(v); } });
        view.setOnClickListener(v -> { point(v); main.music.blip(1); action.run(); });
        stops.add(view);
        if (first == null) { first = view; heartAt = view; }
    }

    /** Several buttons beside each other. */
    Page keys(String[] names, java.util.function.Consumer<String> pressed) {
        LinearLayout line = new LinearLayout(main);
        for (String name : names) {
            TextView key = label(name, 22, Art.ORANGE);
            key.setGravity(Gravity.CENTER);
            key.setPadding(0, px(13), 0, px(13));
            key.setBackground(new Frame(Art.ORANGE, 0xFF000000));
            key.setFocusable(true);
            ring(key);
            if (android.os.Build.VERSION.SDK_INT >= 26) key.setDefaultFocusHighlightEnabled(false);
            key.setOnFocusChangeListener((view, focused) -> { if (focused) { main.music.blip(0); point(view); } });
            key.setOnClickListener(view -> { point(view); main.music.blip(1); pressed.accept(name); });
            LinearLayout.LayoutParams at = new LinearLayout.LayoutParams(0, -2, 1);
            at.setMargins(px(22), px(4), 0, px(4));
            line.addView(key, at);
            stops.add(key);
            if (first == null) { first = key; heartAt = key; }
        }
        box.addView(line);
        return this;
    }

    /** A picture in sharp pixels. */
    private final class Pixels extends ImageView {
        Pixels(Bitmap picture, boolean wide) { super(main); setAdjustViewBounds(wide); setScaleType(ScaleType.FIT_CENTER); show(picture); }
        void show(Bitmap picture) {
            android.graphics.drawable.BitmapDrawable drawable = new android.graphics.drawable.BitmapDrawable(getResources(), picture);
            drawable.setFilterBitmap(false);
            setImageDrawable(drawable);
        }
    }

    /** A line of a list; `mark` at its right. Yellow when it is the chosen one. */
    TextView line(String title, String detail, String mark, boolean chosen, Runnable action) { return row(title, detail, mark, false, chosen, action); }

    /** A line with a picture, in its own colours, or else one of the app's icons in that of the line. */
    void line(Bitmap picture, String icon, String title, String detail, String mark, boolean chosen, Runnable action) {
        line(title, detail, mark, chosen, action);
        FrameLayout row = lastRow;
        ((LayoutParams) row.getChildAt(0).getLayoutParams()).leftMargin = px(46);
        if (picture == null) picture = main.art.icon(icon, chosen ? Art.YELLOW : Art.GREY);
        int side = px(picture != null && picture.getWidth() == 16 && picture == main.art.icon(icon, chosen ? Art.YELLOW : Art.GREY) ? 20 : 36);
        LayoutParams at = new LayoutParams(side, side, Gravity.CENTER_VERTICAL | Gravity.LEFT);
        at.leftMargin = (px(36) - side) / 2;
        if (picture != null) row.addView(new Pixels(picture, false), at);
    }

    private FrameLayout lastRow;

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
        ring(row);
        LinearLayout.LayoutParams outer = new LinearLayout.LayoutParams(-1, -2);
        outer.leftMargin = px(24);
        outer.topMargin = outer.bottomMargin = px(boxed ? 4 : 0);
        if (pairs && boxed) {
            outer.width = 0;
            outer.weight = 1;
            if (pair != null && pair.getChildAt(1) instanceof android.widget.Space) {
                pair.removeViewAt(1);
                pair.addView(row, outer);
            } else {
                box.addView(pair = new LinearLayout(main));
                pair.addView(row, outer);
                pair.addView(new android.widget.Space(main), new LinearLayout.LayoutParams(outer)); // so that a single one is no wider
            }
        } else box.addView(row, outer);
        lastRow = row;
        stops.add(row);
        if (first == null) { first = row; heartAt = row; }
        return right;
    }

    Page toggle(String title, String note, String key, boolean otherwise, Runnable after) {
        return toggle(title, note, () -> main.store.on(key, otherwise), on -> main.store.set(key, on), after);
    }

    Page toggle(String title, String note, BooleanSupplier now, java.util.function.Consumer<Boolean> set, Runnable after) {
        TextView[] state = new TextView[1];
        state[0] = line(title, note, now.getAsBoolean() ? "[ON]" : "[OFF]", false, () -> {
            boolean on = !now.getAsBoolean();
            set.accept(on);
            state[0].setText(on ? "[ON]" : "[OFF]");
            ((View) state[0].getParent()).setContentDescription(title + (note != null ? ", " + note : "") + (on ? ", on" : ", off"));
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

    Page slider(String title, String key, int otherwise, int from, int to) { return slider(title, key, otherwise, from, to, value -> value + "%"); }

    Page slider(String title, String key, int otherwise, int from, int to, IntFunction<String> say) {
        TextView name = label(title + "  " + say.apply(main.store.number(key, otherwise)), 18, Art.WHITE);
        name.setPadding(px(30), px(8), 0, 0);
        box.addView(name);
        SeekBar bar = new SeekBar(main);
        bar.setMax(to - from);
        bar.setKeyProgressIncrement(5);
        bar.setProgress(main.store.number(key, otherwise) - from);
        bar.setPadding(px(34), px(10), px(14), px(10));
        bar.setContentDescription(title);
        ring(bar);
        bar.setOnFocusChangeListener((view, focused) -> { if (focused) { main.music.blip(0); point(view); } });
        bar.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar b, int value, boolean byUser) {
                name.setText(title + "  " + say.apply(value + from));
                main.store.set(key, value + from);
                main.settingsChanged();
            }
            @Override public void onStartTrackingTouch(SeekBar b) {}
            @Override public void onStopTrackingTouch(SeekBar b) {}
        });
        box.addView(bar);
        stops.add(bar);
        return this;
    }

    Page end(String back) {
        if (back == null) return this;
        box = new LinearLayout(main); // at the top as on an iPhone, so that long pages have it at hand
        box.setOrientation(LinearLayout.VERTICAL);
        button(back, null, main::back);
        column.addView(box, 1);
        return this;
    }

    // ===[ Behind it ]===

    private void point(View view) {
        heartAt = view;
        invalidate();
        // Not at the very edge of a television
        if (main.tv) view.post(() -> view.requestRectangleOnScreen(new Rect(0, -px(40), view.getWidth(), view.getHeight() + px(40))));
    }

    /** Where the heart is on the screen, or null. */
    PointF heart() {
        if (heartAt == null || !heartAt.isAttachedToWindow()) return null;
        int[] at = new int[2];
        heartAt.getLocationInWindow(at);
        return new PointF(at[0] - px(14), at[1] + heartAt.getHeight() / 2f);
    }

    /** Where the heart is, to put it there again when the page was built anew. */
    int place() { return stops.indexOf(heartAt); }
    void place(int i) { if (i >= 0 && i < stops.size()) first = heartAt = stops.get(i); }

    @Override protected void dispatchDraw(Canvas canvas) {
        if (scene != null) drawScene(canvas);
        String season = scene == null || Lively.calm(main) ? null : main.season != null ? main.season : scene.equals("garden") ? "blossom" : Surprises.season(Surprises.today(), main.deltarune);
        if (season != null) Lively.weather(canvas, season, getWidth(), getHeight(), dp);
        super.dispatchDraw(canvas);
        boolean rainbow = main.store.soul() == -1;
        if (heartAt != null && heartAt.isAttachedToWindow()) {
            int[] at = new int[2], own = new int[2];
            heartAt.getLocationInWindow(at);
            getLocationInWindow(own);
            Bitmap heart = main.art.heart(rainbow ? Art.rainbow() : main.store.soul(), System.currentTimeMillis() < main.brokenUntil);
            float d = Math.max(1, Math.round(16 * dp / heart.getWidth())) * heart.getWidth();
            float x = at[0] - own[0] - px(heartAt instanceof SeekBar ? 0 : 22), y = at[1] - own[1] + (heartAt.getHeight() - d) / 2f;
            if ("above".equals(heartAt.getTag())) { x = at[0] - own[0] + (heartAt.getWidth() - d) / 2f; y = at[1] - own[1] - d; }
            paint.setFilterBitmap(false);
            canvas.drawBitmap(heart, null, new RectF(x, y, x + d, y + d), paint);
        }
        if (season != null || rainbow) postInvalidateDelayed(66);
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
        Bitmap picture = scene.equals("black") ? null : scene.equals("garden") ? main.art.get("scene_marsh", 0) : wall ? main.art.get("wall", Integer.parseInt(scene.substring(4))) : main.art.get("scene_" + scene, 0);
        if (picture == null && !wall && !scene.equals("black")) picture = main.art.get("scene_cave", 0);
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

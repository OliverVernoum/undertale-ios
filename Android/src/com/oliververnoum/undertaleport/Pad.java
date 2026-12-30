package com.oliververnoum.undertaleport;

import android.content.Context;
import android.graphics.*;
import android.view.*;

/** Over the game: the wall around the picture in portrait, the touch controls, and taps on the picture. Layout as in TouchLayout.swift. */
final class Pad extends View {
    private static final int DPAD = 0, OK = 1, NO = 2, MENU = 3, PAUSE = 4, FAST = 5;
    private static final String[] NAMES = { "dpad", "button_confirm", "button_cancel", "button_menu", "button_pause", "" };

    private static final String[] KEYS = { "dpad", "z", "x", "c", "pause", "fast" };

    private final MainActivity main;
    private final Paint paint = new Paint();
    private final float dp;
    private final float[] cx = new float[6], cy = new float[6], size = new float[6];
    private final int[] owner = { -1, -1, -1, -1, -1, -1 };
    private int arrows;
    private float knobX, knobY;
    /** In pixels of this view. The part of it that is the game and not a border: `game`. */
    final Rect picture = new Rect();
    final RectF game = new RectF();
    final Rect safe = new Rect();
    boolean controls = true, handheld;
    volatile boolean fast;
    /** The fingers move the controls instead of using them. */
    boolean editing;
    private int chosen = DPAD;
    private float grabX, grabY, spread;
    int area = 1;

    private int menuFinger = -1;
    private float startX, startY, lastX, lastY, markX, markY;
    private long startTime;
    private boolean marked;

    Pad(MainActivity main) {
        super(main);
        this.main = main;
        dp = getResources().getDisplayMetrics().density;
        paint.setFilterBitmap(false);
        paint.setAntiAlias(false);
    }

    private boolean tablet() { return getResources().getConfiguration().smallestScreenWidthDp >= 600; }

    // ===[ Layout ]===

    void layoutGame() {
        int w = getWidth(), h = getHeight();
        if (w == 0) return;
        Rect s = new Rect(safe.left, safe.top, w - safe.right, h - safe.bottom);
        boolean portrait = s.height() > s.width(), border = !portrait && !main.deltarune && main.store.number("extras.border", 0) != 0;
        float scale = main.store.number("controls.size", 100) / 100f, big = Math.max(1, scale);
        handheld = portrait && controls && main.store.wall() >= 0;
        Rect room = new Rect(s);
        if (handheld) {
            room.inset((int) (14 * dp), 0);
            room.top += 14 * dp;
            room.bottom -= Math.min(((tablet() ? 200 : 150) * big + 110) * dp, room.height() * 0.55f);
        } else if (portrait) {
            room.top += 48 * dp;
            if (controls) room.bottom -= Math.min(((tablet() ? 200 : 150) * big + 90) * dp, room.height() * 0.45f);
        } else {
            float side = Math.min((controls ? (tablet() ? 162 : 120) * big : main.touch ? 48 : 0) * dp, s.width() / 4f);
            // The controls may lie over a border, not over the game in it.
            float wide = border ? Math.min(s.width(), (s.width() - 2 * side) * 1.5f) : s.width() - 2 * side;
            room.left = (int) (s.centerX() - wide / 2);
            room.right = (int) (s.centerX() + wide / 2);
        }
        int rw = border ? 16 : 4, rh = border ? 9 : 3, unit = border ? 60 : 160;
        int units = Math.max(1, Math.min(room.width() / rw, room.height() / rh));
        if (main.store.on("integerScale") && units >= unit) units = units / unit * unit;
        int pw = units * rw, ph = units * rh, left = room.centerX() - pw / 2, top = portrait ? room.top : room.centerY() - ph / 2;
        picture.set(left, top, left + pw, top + ph);
        game.set(picture);
        if (border) game.inset(pw / 6f, ph / 18f);
        main.pictureChanged(picture);
        place(s, portrait, scale);
        arrange(s);
        invalidate();
    }

    // ===[ The player's own places: for each shape of screen the centre of a control, in parts of the safe area, and its size, in parts of the usual ]===

    private Rect area() { return new Rect(safe.left, safe.top, getWidth() - safe.right, getHeight() - safe.bottom); }
    private String shape() { return handheld ? "handheld" : getHeight() > getWidth() ? "portrait" : "landscape"; }

    private org.json.JSONObject layouts() {
        try { return new org.json.JSONObject(main.store.prefs.getString("controls.layouts", "{}")); } catch (org.json.JSONException e) { return new org.json.JSONObject(); }
    }

    private void arrange(Rect s) {
        org.json.JSONObject own = layouts().optJSONObject(shape());
        for (int i = 0; own != null && i < 6; i++) {
            org.json.JSONArray place = own.optJSONArray(KEYS[i]);
            if (place != null) spot(i, s.left + (float) place.optDouble(0, 0.5) * s.width(), s.top + (float) place.optDouble(1, 0.5) * s.height(),
                size[i] * Math.min(Math.max((float) place.optDouble(2, 1), 0.5f), 2), s);
        }
    }

    /** `factor` changes the size it has now. */
    private void keep(int i, float x, float y, float factor) {
        Rect s = area();
        org.json.JSONObject all = layouts(), own = all.optJSONObject(shape());
        if (own == null) own = new org.json.JSONObject();
        org.json.JSONArray old = own.optJSONArray(KEYS[i]);
        float scale = Math.min(Math.max((old == null ? 1 : (float) old.optDouble(2, 1)) * factor, 0.5f), 2);
        x = Math.min(Math.max(x, s.left + size[i] / 2), s.right - size[i] / 2);
        y = Math.min(Math.max(y, s.top + size[i] / 2), s.bottom - size[i] / 2);
        try {
            own.put(KEYS[i], new org.json.JSONArray().put((x - s.left) / s.width()).put((y - s.top) / s.height()).put(scale));
            all.put(shape(), own);
        } catch (org.json.JSONException e) { throw new IllegalStateException(e); }
        main.store.set("controls.layouts", all.toString());
        layoutGame();
    }

    void resizeChosen(float factor) { keep(chosen, cx[chosen], cy[chosen], factor); }

    /** Only for the way the screen is held now. */
    void resetLayout() {
        org.json.JSONObject all = layouts();
        all.remove(shape());
        main.store.set("controls.layouts", all.toString());
        layoutGame();
    }

    /** One finger moves a control, two change the size of the last one. */
    private void edit(MotionEvent event) {
        float x = event.getX(), y = event.getY();
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                int i = hit(x, y);
                menuFinger = i < 0 ? -1 : event.getPointerId(0);
                if (i < 0) return;
                chosen = i;
                grabX = cx[i] - x;
                grabY = cy[i] - y;
                invalidate();
                break;
            case MotionEvent.ACTION_POINTER_DOWN:
                menuFinger = -1;
                spread = spread(event);
                break;
            case MotionEvent.ACTION_MOVE:
                if (event.getPointerCount() > 1) {
                    float now = spread(event);
                    if (spread > 0 && Math.abs(now / spread - 1) > 0.02f) { resizeChosen(now / spread); spread = now; }
                } else if (menuFinger == event.getPointerId(0)) keep(chosen, x + grabX, y + grabY, 1);
                break;
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_CANCEL:
                menuFinger = -1;
        }
    }

    private static float spread(MotionEvent event) { return (float) Math.hypot(event.getX(0) - event.getX(1), event.getY(0) - event.getY(1)); }

    private void spot(int i, float x, float y, float d, Rect s) {
        size[i] = d;
        cx[i] = Math.min(Math.max(x, s.left + d / 2), s.right - d / 2);
        cy[i] = Math.min(Math.max(y, s.top + d / 2), s.bottom - d / 2);
    }

    private void place(Rect s, boolean portrait, float scale) {
        float narrow = portrait ? Math.min(1, s.width() / (360 * dp)) : 1;
        float pad = (tablet() ? 200 : 150) * narrow * scale * dp, button = (handheld ? tablet() ? 112 : 84 : tablet() ? 90 : 68) * narrow * scale * dp;
        // Smaller until nothing touches, but never too small for a finger.
        while (true) {
            if (handheld) {
                float small = Math.max(44 * dp, button * 0.75f), row = s.bottom - 4 * dp - small / 2, middle = (picture.bottom + row - small / 2) / 2;
                float right = s.right - 14 * dp - button / 2;
                spot(DPAD, s.left + 18 * dp + pad / 2, middle, pad, s);
                spot(OK, right, middle - button * 0.37f, button, s);
                spot(NO, right - button, middle + button * 0.37f, button, s);
                spot(MENU, s.exactCenterX() + small * 0.75f, row, small, s);
                spot(PAUSE, 2 * s.exactCenterX() - cx[MENU], row, small, s);
                spot(FAST, cx[PAUSE] - small * 1.3f, row, Math.max(44 * dp, small * 0.8f), s);
            } else {
                if (portrait) {
                    float y = s.bottom - 16 * dp - s.height() * 0.06f - pad / 2, right = s.right - 16 * dp - button / 2;
                    spot(DPAD, s.left + 16 * dp + pad / 2, y, pad, s);
                    spot(OK, right, y - button * 0.4f, button, s);
                    spot(NO, right - button - 6 * dp, y + button * 0.5f, button, s);
                    spot(MENU, right, y - button * 1.6f, button, s);
                } else {
                    float x = s.right - 6 * dp - button / 2, y = s.bottom - 6 * dp - button * 1.5f;
                    spot(DPAD, s.left + 6 * dp + pad / 2, s.bottom - 16 * dp - pad / 2, pad, s);
                    spot(OK, x, y, button, s);
                    spot(NO, x - button * 0.7f, y + button * 0.95f, button, s);
                    spot(MENU, x, y - button * 1.3f, button, s);
                }
                float d = 44 * dp;
                spot(PAUSE, portrait ? s.right - d / 2 - 4 * dp : s.left + d / 2 + 2 * dp, s.top + d / 2 + 2 * dp, d, s);
                spot(FAST, portrait ? cx[PAUSE] - d - 8 * dp : cx[PAUSE], portrait ? cy[PAUSE] : cy[PAUSE] + d + 8 * dp, d, s);
            }
            boolean crossed = false;
            for (int i = 0; i < 6; i++) for (int j = i + 1; j < 6; j++)
                crossed |= Math.hypot(cx[i] - cx[j], cy[i] - cy[j]) < (size[i] + size[j]) / 2 * 0.98f;
            if (!crossed || pad <= 96 * dp && button <= 44 * dp) return;
            pad = Math.max(Math.min(pad, 96 * dp), pad * 0.97f);
            button = Math.max(Math.min(button, 44 * dp), button * 0.97f);
        }
    }

    @Override protected void onSizeChanged(int w, int h, int oldW, int oldH) { layoutGame(); }

    // ===[ Drawing ]===

    @Override protected void onDraw(Canvas canvas) {
        drawControls(canvas);
        if (!editing) return;
        paint.setColor(Art.YELLOW);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(2 * dp);
        float r = size[chosen] / 2 + 4 * dp;
        canvas.drawRect(cx[chosen] - r, cy[chosen] - r, cx[chosen] + r, cy[chosen] + r, paint);
        paint.setStyle(Paint.Style.FILL);
        letter(canvas, "Drag to move, pinch to resize", getWidth() / 2f, picture.centerY(), 20 * dp);
    }

    private int wallArea() { return main.store.wall() > 0 ? main.store.wall() : area; }

    private void drawControls(Canvas canvas) {
        int look = handheld ? wallArea() : 0;
        if (handheld) drawWall(canvas);
        if (!controls) {
            if (main.touch) drawSpot(canvas, PAUSE, look);
            return;
        }
        paint.setAlpha(handheld ? 255 : Math.max(editing ? 60 : 0, main.store.number("controls.opacity", 50)) * 255 / 100);
        if (main.store.movement() != 0) drawStick(canvas, look);
        else {
            drawSpot(canvas, DPAD, look);
            String[] lit = { "left", "up", "right", "down" };
            for (int i = 0; i < 4; i++) if ((arrows >> i & 1) != 0) draw(canvas, main.art.get("dpad_lit_" + lit[i], 0), cx[DPAD], cy[DPAD], size[DPAD]);
        }
        for (int i = OK; i <= MENU; i++) drawSpot(canvas, i, look);
        if (!handheld) paint.setAlpha(Math.max(102, paint.getAlpha()));
        drawSpot(canvas, PAUSE, look);
        if (main.web == null && main.store.on("controls.fast", true)) drawFast(canvas, look);
        paint.setAlpha(255);
    }

    private void drawWall(Canvas canvas) {
        int line = Art.line(wallArea()), alpha = paint.getAlpha();
        paint.setAlpha(255);
        canvas.save();
        canvas.clipRect(0, 0, getWidth(), getHeight());
        if (android.os.Build.VERSION.SDK_INT >= 26) canvas.clipOutRect(picture); else canvas.clipRect(picture, Region.Op.DIFFERENCE);
        Bitmap wall = main.art.get("wall", wallArea());
        if (wall != null) {
            Paint tiles = new Paint();
            BitmapShader shader = new BitmapShader(wall, Shader.TileMode.REPEAT, Shader.TileMode.REPEAT);
            Matrix matrix = new Matrix();
            matrix.setScale(Math.max(1, Math.round(2 * dp)), Math.max(1, Math.round(2 * dp)));
            shader.setLocalMatrix(matrix);
            tiles.setShader(shader);
            tiles.setFilterBitmap(false);
            canvas.drawPaint(tiles);
        } else {
            canvas.drawColor(line);
            canvas.drawColor(0xB8000000);
        }
        for (int step = 0; step < 8; step++) { // darker towards the bottom
            paint.setColor(Color.argb(step * 13, 0, 0, 0));
            canvas.drawRect(0, getHeight() * step / 8f, getWidth(), getHeight() * (step + 1) / 8f, paint);
        }
        paint.setColor(line);
        canvas.drawRect(picture.left - 6 * dp, picture.top - 6 * dp, picture.right + 6 * dp, picture.bottom + 6 * dp, paint);
        paint.setColor(0xFF000000);
        canvas.drawRect(picture.left - 2 * dp, picture.top - 2 * dp, picture.right + 2 * dp, picture.bottom + 2 * dp, paint);
        canvas.restore();
        paint.setAlpha(alpha);
    }

    private void draw(Canvas canvas, Bitmap bitmap, float x, float y, float d) {
        if (bitmap == null) return;
        // Whole steps of the art's pixels stay sharp.
        float unit = Math.max(1, (float) Math.floor(d / bitmap.getWidth())), w = bitmap.getWidth() * unit, h = bitmap.getHeight() * unit;
        if (d < bitmap.getWidth()) w = h = d;
        canvas.drawBitmap(bitmap, null, new RectF(x - w / 2, y - h / 2, x + w / 2, y + h / 2), paint);
    }

    private void drawSpot(Canvas canvas, int i, int look) {
        boolean down = i != DPAD && owner[i] >= 0;
        Bitmap bitmap = main.art.get(NAMES[i] + (down ? "_pressed" : ""), down ? 0 : look);
        if (bitmap != null) { draw(canvas, bitmap, cx[i], cy[i], size[i]); return; }
        int alpha = paint.getAlpha();
        float r = size[i] / 2;
        paint.setColor(down ? Art.YELLOW : i == DPAD ? Art.WHITE : Art.ORANGE);
        paint.setAlpha(alpha);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(3 * dp);
        if (i == DPAD) {
            canvas.drawRect(cx[i] - r / 3, cy[i] - r, cx[i] + r / 3, cy[i] + r, paint);
            canvas.drawRect(cx[i] - r, cy[i] - r / 3, cx[i] + r, cy[i] + r / 3, paint);
        } else canvas.drawRect(cx[i] - r * 0.8f, cy[i] - r * 0.8f, cx[i] + r * 0.8f, cy[i] + r * 0.8f, paint);
        paint.setStyle(Paint.Style.FILL);
        letter(canvas, new String[] { "", "Z", "X", "C", "=" }[i], cx[i], cy[i], r);
    }

    private void letter(Canvas canvas, String text, float x, float y, float height) {
        paint.setTypeface(main.art.font);
        paint.setTextSize(height);
        paint.setTextAlign(Paint.Align.CENTER);
        canvas.drawText(text, x, y + height * 0.35f, paint);
    }

    /** The pause button with two arrows instead of its bars. */
    private void drawFast(Canvas canvas, int look) {
        Bitmap base = main.art.get("button_pause", look);
        float x = cx[FAST], y = cy[FAST], d = size[FAST], u = d / 24;
        int alpha = paint.getAlpha(), mark = owner[FAST] >= 0 ? Art.YELLOW : look > 0 ? Art.line(look) : Art.ORANGE;
        if (base != null) {
            draw(canvas, base, x, y, d);
            paint.setColor(0xFF000000);
            canvas.drawRect(x - 6 * u, y - 6 * u, x + 6 * u, y + 6 * u, paint);
        }
        paint.setColor(mark);
        paint.setAlpha(alpha);
        for (int arrow = 0; arrow < 2; arrow++) for (int row = -5; row <= 5; row++) {
            float left = x + (arrow * 6 - 6) * u, top = y + (row - 0.5f) * u;
            canvas.drawRect(left, top, left + (6 - Math.abs(row)) * u, top + u, paint);
        }
        paint.setColor(0xFF000000);
        paint.setAlpha(alpha);
    }

    private void drawStick(Canvas canvas, int look) {
        Bitmap ring = main.art.get("stick_ring", look), knob = main.art.get("stick_knob" + (owner[DPAD] >= 0 ? "_pressed" : ""), owner[DPAD] >= 0 ? 0 : look);
        float d = size[DPAD], x = cx[DPAD] + knobX * d * 0.28f, y = cy[DPAD] + knobY * d * 0.28f;
        if (ring != null && knob != null) {
            draw(canvas, ring, cx[DPAD], cy[DPAD], d);
            draw(canvas, knob, x, y, d * 0.45f);
            return;
        }
        int alpha = paint.getAlpha();
        paint.setColor(Art.WHITE);
        paint.setAlpha(alpha);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(3 * dp);
        canvas.drawCircle(cx[DPAD], cy[DPAD], d / 2, paint);
        paint.setStyle(Paint.Style.FILL);
        canvas.drawCircle(x, y, d * 0.2f, paint);
    }

    // ===[ Fingers ]===

    private float homeX, homeY;
    private boolean floats;

    @Override public boolean onTouchEvent(MotionEvent event) {
        if (editing) { edit(event); return true; }
        int index = event.getActionIndex(), id = event.getPointerId(index);
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
            case MotionEvent.ACTION_POINTER_DOWN:
                main.touched();
                down(id, event.getX(index), event.getY(index));
                break;
            case MotionEvent.ACTION_MOVE:
                for (int i = 0; i < event.getPointerCount(); i++) move(event.getPointerId(i), event.getX(i), event.getY(i));
                break;
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_POINTER_UP:
                up(id, event.getX(index), event.getY(index), true);
                break;
            case MotionEvent.ACTION_CANCEL:
                letGo();
        }
        return true;
    }

    void letGo() {
        for (int i = 0; i < owner.length; i++) if (owner[i] >= 0) up(owner[i], 0, 0, false);
        menuFinger = -1;
    }

    private int hit(float x, float y) {
        int best = -1;
        float nearest = Float.MAX_VALUE;
        for (int i = 0; i < 6; i++) {
            if (!controls && i != PAUSE || i == FAST && (main.web != null || !main.store.on("controls.fast", true))) continue;
            float distance = (float) Math.hypot(x - cx[i], y - cy[i]) - size[i] / 2; // a little beside it counts too
            if (distance < (i == DPAD ? 18 : 10) * dp && distance < nearest) { nearest = distance; best = i; }
        }
        return best;
    }

    private void down(int id, float x, float y) {
        int i = hit(x, y);
        // The floating joystick comes to the thumb, anywhere on its side below the picture or beside it
        if (i < 0 && controls && main.store.movement() == 2 && owner[DPAD] < 0 && !picture.contains((int) x, (int) y)
            && (cx[DPAD] < getWidth() / 2f) == (x < getWidth() / 2f) && (!handheld || y > picture.bottom)) {
            homeX = cx[DPAD]; homeY = cy[DPAD];
            cx[DPAD] = x; cy[DPAD] = y;
            floats = true;
            i = DPAD;
        }
        if (i < 0) { pictureDown(id, x, y); return; }
        if (i == PAUSE) { main.pause(); return; }
        if (owner[i] >= 0) return;
        owner[i] = id;
        if (i == DPAD) steer(x, y);
        else if (i == FAST) fast = true;
        else main.keys.set(new int[] { 0, Keys.Z, Keys.X, Keys.C }[i], true, "touch");
        if (main.store.on("controls.haptics", true)) performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY);
        invalidate();
    }

    private void steer(float x, float y) {
        float r = size[DPAD] / 2, dx = (x - cx[DPAD]) / r, dy = (y - cy[DPAD]) / r, length = Math.max(1, (float) Math.hypot(dx, dy));
        knobX = dx / length;
        knobY = dy / length;
        int now = Keys.sectors(dx, dy, main.store.movement() != 0 ? 0.3f : 0.2f, arrows);
        if (now != arrows) main.keys.arrows(arrows = now, "touch");
        invalidate();
    }

    private void move(int id, float x, float y) {
        if (owner[DPAD] == id) steer(x, y);
        if (menuFinger != id) return;
        lastX = x; lastY = y;
        // Slow from the beginning is no swipe either.
        if (!marked && android.os.SystemClock.uptimeMillis() - startTime <= 300) return;
        if (!marked || Math.hypot(x - markX, y - markY) > 8 * dp) mark(x, y);
    }

    private void up(int id, float x, float y, boolean counts) {
        for (int i = 0; i < 6; i++) {
            if (owner[i] != id) continue;
            owner[i] = -1;
            if (i == DPAD) {
                main.keys.arrows(arrows = 0, "touch");
                knobX = knobY = 0;
                if (floats) { cx[DPAD] = homeX; cy[DPAD] = homeY; floats = false; }
            }
            else if (i == FAST) fast = false;
            else main.keys.set(new int[] { 0, Keys.Z, Keys.X, Keys.C }[i], false, "touch");
            invalidate();
        }
        if (menuFinger != id) return;
        menuFinger = -1;
        if (!counts) return;
        float dx = x - startX, dy = y - startY, far = (float) Math.hypot(dx, dy);
        if (marked) tap(x, y, far > 24 * dp ? Engine.DROP : Engine.CHOOSE);
        else if (far < 32 * dp) tap(startX, startY, Engine.CHOOSE);
        else {
            int arrow = Math.abs(dx) > Math.abs(dy) ? dx > 0 ? Keys.RIGHT : Keys.LEFT : dy > 0 ? Keys.DOWN : Keys.UP;
            main.gl.queueEvent(() -> { if (Engine.isRunning()) Engine.swipe(arrow); });
        }
    }

    // GameViewController.swift, MenuTouch: a quick tap chooses, a resting finger marks, a quick stroke is an arrow key.
    private void pictureDown(int id, float x, float y) {
        if (menuFinger >= 0 || !main.store.on("controls.touchMenus", true) || !game.contains(x, y)) return;
        // Without a menu there is nothing to aim at, and the bar of FIGHT needs the very moment.
        if (!main.menuOpen) { tap(x, y, Engine.CHOOSE); return; }
        menuFinger = id;
        startX = lastX = x; startY = lastY = y;
        marked = false;
        long time = startTime = android.os.SystemClock.uptimeMillis();
        postDelayed(() -> { if (menuFinger == id && startTime == time && !marked && Math.hypot(lastX - startX, lastY - startY) < 12 * dp) mark(startX, startY); }, 90);
    }

    private void mark(float x, float y) {
        marked = true;
        markX = x; markY = y;
        tap(x, y, Engine.POINT);
    }

    private void tap(float x, float y, int kind) {
        float px = (x - game.left) / game.width(), py = (y - game.top) / game.height();
        main.gl.queueEvent(() -> { if (Engine.isRunning()) Engine.tap(px, py, kind); });
    }
}

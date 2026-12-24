package com.oliververnoum.undertaleport;

import android.app.Activity;
import android.content.*;
import android.content.pm.PackageManager;
import android.media.AudioManager;
import android.net.Uri;
import android.opengl.GLSurfaceView;
import android.os.*;
import android.text.*;
import android.view.*;
import android.view.inputmethod.InputMethodManager;
import android.widget.*;
import java.io.*;
import java.util.*;

public final class MainActivity extends Activity {
    interface Builder { Page build(); }

    Store store;
    Art art;
    Music music;
    Updates updates;
    Game game;
    GLSurfaceView gl;
    Pad pad;
    final Keys keys = new Keys();
    boolean deltarune, touch;
    volatile boolean front, inGame, menuOpen, fastKey;

    private FrameLayout root, menus;
    private Menus pages;
    private final ArrayList<Builder> stack = new ArrayList<>();
    private Page page;
    private TextView loading, toast;
    private EditText input;
    private boolean typing, padUsed, busy;
    private int stickBefore, hatBefore, redBefore;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        try { android.system.Os.setenv("TMPDIR", getCacheDir().getPath(), true); } catch (android.system.ErrnoException e) { throw new IllegalStateException(e); }
        store = new Store(getApplicationContext());
        art = new Art(getAssets(), new File(getFilesDir(), "walls"), new File(getFilesDir(), "art"));
        music = new Music(this);
        game = new Game(this);
        pages = new Menus(this);
        updates = new Updates(this);
        touch = getPackageManager().hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN);
        setVolumeControlStream(AudioManager.STREAM_MUSIC);
        if (Build.VERSION.SDK_INT >= 28) getWindow().getAttributes().layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;

        root = new FrameLayout(this);
        gl = new GLSurfaceView(this);
        gl.setEGLContextClientVersion(3);
        gl.setEGLConfigChooser(8, 8, 8, 0, 0, 0);
        gl.setPreserveEGLContextOnPause(true);
        gl.setRenderer(game);
        gl.setRenderMode(GLSurfaceView.RENDERMODE_WHEN_DIRTY);
        root.addView(gl, new FrameLayout.LayoutParams(-1, -1));
        input = new EditText(this);
        input.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS | InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD);
        input.setAlpha(0);
        input.setVisibility(View.GONE);
        input.addTextChangedListener(new TextWatcher() {
            private boolean own;
            @Override public void beforeTextChanged(CharSequence s, int a, int b, int c) {}
            @Override public void onTextChanged(CharSequence s, int start, int before, int count) {
                if (own) return;
                for (int i = count; i < before; i++) game.typed.add(8);
                for (int i = before; i < count; i++) game.typed.add((int) s.charAt(start + i));
            }
            @Override public void afterTextChanged(Editable s) { // something must stay for backspace
                if (own || s.length() > 0 && s.length() < 200) return;
                own = true; s.replace(0, s.length(), "...."); own = false;
            }
        });
        root.addView(input, new FrameLayout.LayoutParams(1, 1));
        pad = new Pad(this);
        root.addView(pad, new FrameLayout.LayoutParams(-1, -1));
        loading = new TextView(this);
        loading.setText("Loading…");
        loading.setTypeface(art.font);
        loading.setTextColor(Art.WHITE);
        loading.setTextSize(20);
        loading.setVisibility(View.GONE);
        root.addView(loading, new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER));
        toast = new TextView(this);
        toast.setTypeface(art.font);
        toast.setTextColor(Art.WHITE);
        toast.setTextSize(18);
        toast.setGravity(Gravity.CENTER);
        toast.setAlpha(0);
        FrameLayout.LayoutParams top = new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.CENTER_HORIZONTAL);
        top.topMargin = (int) (12 * getResources().getDisplayMetrics().density);
        root.addView(toast, top);
        menus = new FrameLayout(this);
        root.addView(menus, new FrameLayout.LayoutParams(-1, -1));
        root.setOnApplyWindowInsetsListener((view, insets) -> {
            if (Build.VERSION.SDK_INT >= 28 && insets.getDisplayCutout() != null) {
                DisplayCutout cut = insets.getDisplayCutout();
                pad.safe.set(cut.getSafeInsetLeft(), cut.getSafeInsetTop(), cut.getSafeInsetRight(), cut.getSafeInsetBottom());
            } else pad.safe.setEmpty();
            menus.setPadding(pad.safe.left, 0, pad.safe.right, 0);
            pad.layoutGame();
            return insets;
        });
        setContentView(root);
        pad.controls = touch;
        LinkedHashMap<String, Long> missing = store.missing();
        if (missing.isEmpty()) home(); else unpack(missing);
        if (store.on("updates.look", true)) updates.look(true);
        // Only in the build for the emulator, see tools/try.sh
        File clip = new File(store.folder(false), "test-small.mp4");
        if (clip.isFile()) gl.queueEvent(() -> android.util.Log.i("VideoTest", Engine.videoTest(clip.getPath(), new File(store.folder(false), "test-large.mp4").getPath())));
    }

    float screenWidth() { return getResources().getDisplayMetrics().widthPixels; }
    boolean portrait() { android.util.DisplayMetrics m = getResources().getDisplayMetrics(); return m.heightPixels > m.widthPixels; }
    int mewSkin() {
        boolean picture = new File(store.folder(false), "mewmew_skin.png").isFile();
        int skin = store.number("extras.mewSkin", picture ? 3 : 0);
        return skin == 3 && !picture ? 2 : skin;
    }

    // ===[ First start ]===

    private void unpack(LinkedHashMap<String, Long> missing) {
        long total = 0;
        for (long size : missing.values()) total += size;
        long all = total, free = new StatFs(getFilesDir().getPath()).getAvailableBytes();
        if (free < all + 100_000_000L) {
            stack.clear();
            open(() -> new Page(this, "UNDERTALE", "cave", false).box(null)
                .text("Not enough free space. The games need " + (all / 1_000_000 + 100) + " MB and " + free / 1_000_000 + " MB is free. Make room and open the app again.", Art.WHITE));
            return;
        }
        work("Getting the games ready. This happens once.", all, more -> { store.unpack(missing, more); return null; });
    }

    boolean isBusy() { return busy; }

    interface Work { String run(GameZip.Progress more) throws IOException; }

    /** Something long with files, off the UI thread. It returns what to say at the end. `all` 0 = unknown. */
    void work(String title, long all, Work work) {
        open(() -> new Page(this, "ONE MOMENT", "cave", false).box(null).text(title, Art.WHITE).note("Keep the app open."));
        TextView progress = new TextView(this);
        progress.setTypeface(art.font);
        progress.setTextColor(Art.YELLOW);
        progress.setTextSize(24);
        FrameLayout.LayoutParams at = new FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
        at.bottomMargin = (int) (60 * getResources().getDisplayMetrics().density);
        root.addView(progress, at);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        busy = true;
        new Thread(() -> {
            long[] done = { 0, -1 };
            String said;
            try {
                said = work.run(bytes -> {
                    done[0] += bytes;
                    long now = all > 0 ? done[0] * 100 / all : done[0] / 10_000_000 * 10;
                    if (now != done[1]) { done[1] = now; runOnUiThread(() -> progress.setText(now + (all > 0 ? "%" : " MB"))); }
                });
            } catch (IOException | RuntimeException e) { said = "The files could not be copied: " + e.getMessage(); }
            String result = said;
            runOnUiThread(() -> {
                busy = false;
                getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                root.removeView(progress);
                home();
                if (result != null) say(result);
            });
        }, "files").start();
    }

    private boolean adding; // to DELTARUNE

    void pickGame(boolean dr) {
        adding = dr;
        startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*")
            .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true), 3);
    }

    private void addGames(Intent data) {
        ArrayList<Uri> files = new ArrayList<>();
        if (data.getClipData() != null) for (int i = 0; i < data.getClipData().getItemCount(); i++) files.add(data.getClipData().getItemAt(i).getUri());
        else if (data.getData() != null) files.add(data.getData());
        boolean dr = adding;
        work("Adding " + (dr ? "DELTARUNE." : "UNDERTALE."), 0, more -> {
            for (Uri file : files) try (InputStream in = getContentResolver().openInputStream(file)) { GameZip.add(in, store.folder(dr), dr, part -> Engine.probe(part.getPath()), more); }
            if (!dr) return "UNDERTALE is ready. You can delete the file you picked.";
            return "DELTARUNE has these chapters now: " + store.chapters() + ". You can delete the files you picked.";
        });
    }

    // ===[ Pages ]===

    void home() {
        stack.clear();
        deltarune = false;
        open(pages::chooser);
    }

    void open(Builder builder) {
        stack.add(builder);
        show(true);
    }

    /** Builds the page on top again, for instance after something on it changed. */
    void refresh() { show(false); }

    private void show(boolean top) {
        int scroll = !top && page != null ? page.scroll.getScrollY() : 0;
        menus.removeAllViews();
        page = null;
        if (stack.isEmpty()) return;
        page = stack.get(stack.size() - 1).build();
        menus.addView(page, new FrameLayout.LayoutParams(-1, -1));
        Page now = page;
        now.post(() -> { now.scroll.scrollTo(0, scroll); if (now.first != null && !now.isInTouchMode()) now.first.requestFocus(); });
        music.update();
    }

    void back() {
        if (busy) return;
        if (stack.size() > 1) {
            stack.remove(stack.size() - 1);
            show(true);
        } else if (inGame) resume();
        else moveTaskToBack(true);
    }

    /** Something to read, with OK under it. */
    void say(String text) {
        open(() -> {
            Page message = new Page(this, "", "cave", true).box(null).text(text, Art.WHITE);
            message.button("OK", null, this::back);
            return message;
        });
    }

    void ask(String text, String yes, Runnable action) {
        open(() -> {
            Page question = new Page(this, "", "cave", true).box(null).text(text, Art.WHITE);
            question.button(yes, null, () -> { back(); action.run(); });
            question.button("Cancel", null, this::back);
            return question;
        });
    }

    void found(String award) {
        List<String> new_ = store.unlock(Collections.singletonList(award));
        if (!new_.isEmpty()) say("Achievement: " + new_.get(0) + "\nThe rainbow soul is yours.");
    }

    void settingsChanged() {
        gl.queueEvent(game::applySettings);
        music.update();
        pad.layoutGame();
    }

    // ===[ Playing ]===

    void play(Game.Run run) {
        stack.clear();
        menus.removeAllViews();
        page = null;
        inGame = true;
        deltarune = run.deltarune;
        pad.area = run.deltarune ? store.number("lastLook", 6) : store.number("lastArea", 1);
        loading(true);
        pad.layoutGame();
        gl.queueEvent(() -> game.run = run);
        resume();
    }

    void loading(boolean on) { loading.setVisibility(on ? View.VISIBLE : View.GONE); }

    void pictureChanged(android.graphics.Rect picture) {
        game.picture = new android.graphics.Rect(picture);
        gl.requestRender();
    }

    void resume() {
        stack.clear();
        menus.removeAllViews();
        page = null;
        keys.clear();
        pad.layoutGame();
        getSystemService(AudioManager.class).requestAudioFocus(focus -> { if (focus < 0 && inGame) pause(); }, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        gl.queueEvent(() -> game.setActive(true));
        gl.setRenderMode(GLSurfaceView.RENDERMODE_CONTINUOUSLY);
        pad.requestFocus();
    }

    void pause() {
        if (!inGame || !stack.isEmpty() || pad.editing) return;
        rest();
        open(pages::pause);
    }

    private void rest() {
        pad.letGo();
        keys.clear();
        fastKey = false;
        wantText(false);
        getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        gl.queueEvent(() -> game.setActive(false));
        gl.setRenderMode(GLSurfaceView.RENDERMODE_WHEN_DIRTY);
    }

    void restartBattle() {
        gl.queueEvent(Engine::stop);
        loading(true);
        resume();
    }

    void quit() { gl.queueEvent(() -> game.leave(null, null)); }

    /** The game ended, by itself or not. */
    void left(String error, String result) {
        boolean dojo = game.run != null && game.run.battles != null, dr = deltarune;
        inGame = false;
        loading(false);
        rest();
        gl.queueEvent(() -> game.run = null);
        gl.requestRender();
        home();
        deltarune = dr;
        stack.add(pages::home);
        if (dojo && error == null) stack.add(pages::dojo);
        show(true);
        if (error != null || result != null) say(error != null ? error : result);
    }

    void areaChanged(int area, boolean newWall) {
        if (newWall) art.forget("wall_area" + area);
        store.set(deltarune ? "lastLook" : "lastArea", area);
        pad.area = area;
        pad.invalidate();
    }

    void toast(List<String> titles) {
        toast.setText(titles.size() > 3 ? "Achievements\n" + titles.size() + " new ones, see the menu" : "Achievement\n" + String.join("\n", titles));
        int side = (int) (14 * getResources().getDisplayMetrics().density);
        toast.setPadding(side, side, side, side);
        toast.setBackground(new Page(this, "", null, true).new Frame(Art.WHITE, 0xFF000000));
        toast.animate().cancel();
        toast.setAlpha(1);
        toast.animate().alpha(0).setStartDelay(3200).setDuration(300);
    }

    // ===[ Moving the touch controls ]===

    private final ArrayList<Builder> before = new ArrayList<>();
    private View editBar;

    /** From the settings; Done goes back there. */
    void editControls() {
        before.clear();
        before.addAll(stack);
        stack.clear();
        menus.removeAllViews();
        page = null;
        if (!inGame) pad.area = deltarune ? store.number("lastLook", 6) : store.number("lastArea", 1);
        pad.controls = pad.editing = true;
        pad.layoutGame();
        LinearLayout bar = new LinearLayout(this);
        int side = (int) (8 * getResources().getDisplayMetrics().density);
        String[] names = { "-", "+", "Reset", "Done" }, spoken = { "Smaller", "Larger", "Reset all buttons", "Done" };
        Runnable[] actions = { () -> pad.resizeChosen(1 / 1.1f), () -> pad.resizeChosen(1.1f), pad::resetLayout, this::endEditing };
        for (int i = 0; i < names.length; i++) {
            Runnable action = actions[i];
            TextView button = new TextView(this);
            button.setText(names[i]);
            button.setContentDescription(spoken[i]);
            button.setTypeface(art.font);
            button.setTextSize(20);
            button.setTextColor(Art.ORANGE);
            button.setGravity(Gravity.CENTER);
            button.setMinWidth(6 * side);
            button.setPadding(2 * side, side + side / 2, 2 * side, side + side / 2);
            button.setBackground(new Page(this, "", null, true).new Frame(Art.ORANGE, 0xFF000000));
            button.setOnClickListener(view -> action.run());
            LinearLayout.LayoutParams at = new LinearLayout.LayoutParams(-2, -2);
            at.setMargins(side / 2, 0, side / 2, 0);
            bar.addView(button, at);
        }
        FrameLayout.LayoutParams at = new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER_HORIZONTAL);
        at.topMargin = pad.safe.top + 8 * side; // clear of the pause button in the corner
        editBar = bar;
        root.addView(bar, at);
    }

    void endEditing() {
        root.removeView(editBar);
        editBar = null;
        pad.editing = false;
        pad.controls = touch && !padUsed;
        pad.layoutGame();
        stack.addAll(before);
        show(true);
    }

    // ===[ Input ]===

    /** Fingers bring the touch controls back after a controller hid them. */
    void touched() {
        if (!padUsed) return;
        padUsed = false;
        pad.controls = touch;
        pad.layoutGame();
    }

    private void padInput() {
        if (padUsed || !touch) return;
        padUsed = true;
        pad.controls = false;
        pad.layoutGame();
    }

    void wantText(boolean on) {
        if (on == typing) return;
        typing = on;
        runOnUiThread(() -> {
            InputMethodManager keyboard = getSystemService(InputMethodManager.class);
            input.setVisibility(on ? View.VISIBLE : View.GONE);
            if (on) { input.setText("...."); game.typed.clear(); input.requestFocus(); keyboard.showSoftInput(input, 0); }
            else { keyboard.hideSoftInputFromWindow(input.getWindowToken(), 0); game.typed.clear(); }
        });
    }

    @Override public boolean dispatchKeyEvent(KeyEvent event) {
        int code = event.getKeyCode();
        boolean down = event.getAction() == KeyEvent.ACTION_DOWN, controller = event.isFromSource(InputDevice.SOURCE_GAMEPAD);
        if (pad.editing) {
            if (code == KeyEvent.KEYCODE_BACK || code == KeyEvent.KEYCODE_ESCAPE || code == KeyEvent.KEYCODE_BUTTON_B) {
                if (!down) endEditing();
                return true;
            }
            return super.dispatchKeyEvent(event);
        }
        if (!stack.isEmpty() || !inGame) {
            if (code == KeyEvent.KEYCODE_BACK || code == KeyEvent.KEYCODE_BUTTON_B || code == KeyEvent.KEYCODE_X || code == KeyEvent.KEYCODE_ESCAPE
                || code == KeyEvent.KEYCODE_BUTTON_SELECT && inGame) {
                if (!down) back();
                return true;
            }
            if (code == KeyEvent.KEYCODE_Z || code == KeyEvent.KEYCODE_BUTTON_A)
                return super.dispatchKeyEvent(new KeyEvent(event.getDownTime(), event.getEventTime(), event.getAction(), KeyEvent.KEYCODE_DPAD_CENTER, event.getRepeatCount()));
            return super.dispatchKeyEvent(event);
        }
        if (code == KeyEvent.KEYCODE_VOLUME_UP || code == KeyEvent.KEYCODE_VOLUME_DOWN || code == KeyEvent.KEYCODE_VOLUME_MUTE) return super.dispatchKeyEvent(event);
        if (controller) padInput();
        String source = "keys" + event.getDeviceId();
        int key = 0;
        switch (code) {
            case KeyEvent.KEYCODE_DPAD_LEFT: key = Keys.LEFT; break;
            case KeyEvent.KEYCODE_DPAD_UP: key = Keys.UP; break;
            case KeyEvent.KEYCODE_DPAD_RIGHT: key = Keys.RIGHT; break;
            case KeyEvent.KEYCODE_DPAD_DOWN: key = Keys.DOWN; break;
            // A remote control has no more than these: OK, play/pause and menu are Z, X and C.
            case KeyEvent.KEYCODE_BUTTON_A: case KeyEvent.KEYCODE_DPAD_CENTER: case KeyEvent.KEYCODE_ENTER: case KeyEvent.KEYCODE_NUMPAD_ENTER: key = Keys.Z; break;
            case KeyEvent.KEYCODE_BUTTON_B: case KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE: case KeyEvent.KEYCODE_SHIFT_LEFT: case KeyEvent.KEYCODE_SHIFT_RIGHT: key = Keys.X; break;
            case KeyEvent.KEYCODE_BUTTON_X: case KeyEvent.KEYCODE_BUTTON_Y: case KeyEvent.KEYCODE_BUTTON_START: case KeyEvent.KEYCODE_MENU:
            case KeyEvent.KEYCODE_CTRL_LEFT: case KeyEvent.KEYCODE_CTRL_RIGHT: key = Keys.C; break;
            case KeyEvent.KEYCODE_Z: if (!typing) key = Keys.Z; break;
            case KeyEvent.KEYCODE_X: if (!typing) key = Keys.X; break;
            case KeyEvent.KEYCODE_C: if (!typing) key = Keys.C; break;
            case KeyEvent.KEYCODE_BUTTON_R1: case KeyEvent.KEYCODE_BUTTON_R2: case KeyEvent.KEYCODE_MEDIA_FAST_FORWARD: fastKey = down; return true;
            case KeyEvent.KEYCODE_BACK: case KeyEvent.KEYCODE_ESCAPE: case KeyEvent.KEYCODE_BUTTON_SELECT: if (!down) pause(); return true;
        }
        if (key == 0) return super.dispatchKeyEvent(event); // letters of a keyboard while the game wants some
        if (event.getRepeatCount() == 0) keys.set(key, down, source);
        return true;
    }

    @Override public boolean dispatchGenericMotionEvent(MotionEvent event) {
        if (!inGame || !stack.isEmpty() || pad.editing || !event.isFromSource(InputDevice.SOURCE_JOYSTICK) || event.getAction() != MotionEvent.ACTION_MOVE)
            return super.dispatchGenericMotionEvent(event);
        padInput();
        float hx = event.getAxisValue(MotionEvent.AXIS_HAT_X), hy = event.getAxisValue(MotionEvent.AXIS_HAT_Y);
        hatBefore = Keys.sectors(hx, hy, 0.5f, 0);
        stickBefore = Keys.sectors(event.getAxisValue(MotionEvent.AXIS_X), event.getAxisValue(MotionEvent.AXIS_Y), 0.35f, stickBefore);
        String source = "stick" + event.getDeviceId();
        keys.arrows(hatBefore != 0 ? hatBefore : stickBefore, source); // never both, so never left and right at once
        // The right stick is Mad Mew Mew's red half: J I L K
        redBefore = typing ? 0 : Keys.sectors(event.getAxisValue(MotionEvent.AXIS_Z), event.getAxisValue(MotionEvent.AXIS_RZ), 0.35f, redBefore);
        for (int i = 0; i < 4; i++) keys.set(new int[] { 74, 73, 76, 75 }[i], (redBefore >> i & 1) != 0, source);
        fastKey = Math.max(event.getAxisValue(MotionEvent.AXIS_RTRIGGER), event.getAxisValue(MotionEvent.AXIS_GAS)) > 0.4f;
        return true;
    }

    // ===[ Saves in and out ]===

    void pickExport() {
        startActivityForResult(new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("application/zip")
            .putExtra(Intent.EXTRA_TITLE, (deltarune ? "DELTARUNE" : "UNDERTALE") + " saves.zip"), 1);
    }

    void pickImport() {
        startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"), 2);
    }

    @Override protected void onActivityResult(int request, int result, Intent data) {
        Uri uri = data == null ? null : data.getData();
        if (result == RESULT_OK && request == 3 && data != null) { addGames(data); return; }
        if (result != RESULT_OK || uri == null) return;
        try {
            if (request == 1) {
                try (OutputStream out = getContentResolver().openOutputStream(uri)) { store.exportSaves(deltarune, out); }
                say("Your saves are in that file now.");
            } else {
                int count;
                try (InputStream in = getContentResolver().openInputStream(uri)) { count = store.importSaves(deltarune, in); }
                say(count + " save files came in. The ones from before are kept inside the app.");
            }
        } catch (IOException | RuntimeException e) { say("That did not work: " + e.getMessage()); }
    }

    // ===[ Android ]===

    @Override protected void onResume() {
        super.onResume();
        front = true;
        gl.onResume();
        music.update();
    }

    @Override protected void onPause() {
        front = false;
        pause();
        gl.queueEvent(music::stop);
        gl.onPause(); // waits until what was queued is done
        super.onPause();
    }

    @Override protected void onDestroy() {
        if (isFinishing()) System.exit(0); // the engine is one of a kind; saves are written when the game saves
        super.onDestroy();
    }

    @Override public void onTrimMemory(int level) {
        super.onTrimMemory(level);
        if (inGame && front) gl.queueEvent(() -> { if (Engine.isRunning()) Engine.memoryWarning(); });
    }

    @Override public void onConfigurationChanged(android.content.res.Configuration configuration) {
        super.onConfigurationChanged(configuration);
        root.post(() -> { pad.layoutGame(); gl.queueEvent(game::applySettings); if (!stack.isEmpty()) refresh(); });
    }

    @Override public void onWindowFocusChanged(boolean focused) {
        super.onWindowFocusChanged(focused);
        if (focused) getWindow().getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_FULLSCREEN
            | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_LAYOUT_STABLE);
    }
}

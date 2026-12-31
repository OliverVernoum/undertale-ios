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
    Pictures pictures;
    Lively lively;
    String season; // only for the photographs in the emulator, else by the date
    Updates updates;
    Game game;
    Discord discord;
    GLSurfaceView gl;
    Pad pad;
    final Keys keys = new Keys();
    boolean deltarune, touch;
    /** A television, Fire TV above all: seen from far away, with a remote. Phones and tablets never. */
    boolean tv;
    TvFiles tvFiles;
    /** On a television: where the heart was on each page that another was opened from, to come back to it. */
    private final Map<Builder, Integer> places = new IdentityHashMap<>();
    volatile boolean front, inGame, menuOpen, fastKey, fastAxis;
    /** The heart of the menus is broken for a minute after walking out of a battle. */
    long brokenUntil;

    private FrameLayout root, menus;
    Menus pages;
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
        store.enableOwnMods();
        store.started();
        art = new Art(getAssets(), new File(getFilesDir(), "walls"), new File(getFilesDir(), "art"));
        music = new Music(this);
        pictures = new Pictures(this);
        game = new Game(this);
        discord = new Discord(getApplicationContext(), store);
        pages = new Menus(this);
        updates = new Updates(this);
        touch = getPackageManager().hasSystemFeature(PackageManager.FEATURE_TOUCHSCREEN)
            && getSystemService(android.app.UiModeManager.class).getCurrentModeType() != android.content.res.Configuration.UI_MODE_TYPE_TELEVISION;
        tv = fireTv() || getSystemService(android.app.UiModeManager.class).getCurrentModeType() == android.content.res.Configuration.UI_MODE_TYPE_TELEVISION;
        tvFiles = new TvFiles(this);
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
        loading.setTextSize(tv ? 25 : 20);
        loading.setVisibility(View.GONE);
        root.addView(loading, new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER));
        toast = new TextView(this);
        toast.setTypeface(art.font);
        toast.setTextColor(Art.WHITE);
        toast.setTextSize(tv ? 23 : 18);
        toast.setGravity(Gravity.CENTER);
        toast.setAlpha(0);
        FrameLayout.LayoutParams top = new FrameLayout.LayoutParams(-2, -2, Gravity.TOP | Gravity.CENTER_HORIZONTAL);
        top.topMargin = (int) ((tv ? 32 : 12) * getResources().getDisplayMetrics().density);
        toast.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        root.addView(toast, top);
        menus = new FrameLayout(this);
        root.addView(menus, new FrameLayout.LayoutParams(-1, -1));
        lively = new Lively(this);
        root.addView(lively, new FrameLayout.LayoutParams(-1, -1));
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
        showControls();
        LinkedHashMap<String, Long> missing = store.missing();
        if (missing.isEmpty()) { home(); makeLook(); pictures.makeIfNeeded(); } else unpack(missing);
        if (store.on("updates.look", true)) updates.look(true);
        // Android may have closed the app while its file picker was open: the answer still belongs to the same game
        if (state == null) want(getIntent());
        if (state != null) { deltarune = state.getBoolean("deltarune"); adding = state.getBoolean("adding"); modKind = state.getInt("modKind"); }
        // Only in the build for the emulator, see tools/try.sh
        File clip = new File(store.folder(false), "test-small.mp4");
        if (clip.isFile()) { store.set("test.dog", true); store.set("icon.asked", true); }
        if (clip.isFile() && getIntent().hasExtra("hosts")) {
            pictures.pretend();
            toast(Collections.singletonList("A Soft Landing"));
            String which = String.valueOf(getIntent().getStringExtra("hosts"));
            open(which.equals("awards") ? pages::awards : which.equals("extras") ? pages::extras : pages::wardrobe);
        }
        if (clip.isFile() && getIntent().hasExtra("discord")) { Discord.id = getIntent().getStringExtra("discord"); store.set("discord", true); }
        if (clip.isFile() && getIntent().hasExtra("season")) { season = getIntent().getStringExtra("season"); lively.wait = 1000; pictures.pretend(); }
        if (clip.isFile() && getIntent().hasExtra("garden")) { deltarune = true; pictures.pretend(); open(pages::home); open(pages::garden); }
        if (clip.isFile() && getIntent().hasExtra("save")) {
            String[] save = new String[549];
            Arrays.fill(save, "0");
            save[0] = "Chara"; save[1] = "3"; save[547] = "90"; save[548] = "117000";
            try { store.saves(false).add(Collections.singletonMap("file0", String.join("\n", save).getBytes())); } catch (IOException e) { android.util.Log.e("SaveTest", "failed", e); }
            open(pages::saves);
        }
        if (clip.isFile() && getIntent().hasExtra("report")) try { android.util.Log.i("ReportTest", report().length() + " letters"); } catch (IOException e) { android.util.Log.e("ReportTest", "failed", e); }
        if (clip.isFile() && getIntent().hasExtra("photo")) {
            android.graphics.Bitmap picture = android.graphics.Bitmap.createBitmap(640, 480, android.graphics.Bitmap.Config.ARGB_8888);
            picture.eraseColor(0xFF204080);
            open(() -> pages.photo(picture, Art.line(3)));
        }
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
        progress.setTextSize(tv ? 30 : 24);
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
                makeLook();
                pictures.makeIfNeeded();
            });
        }, "files").start();
    }

    private boolean lookWaits, drawing;

    /** There is something to draw on. */
    void canDraw() {
        drawing = true;
        if (lookWaits && !inGame) makeLook();
        quick();
    }

    /** From a long press on the app's icon: the game to go straight into. */
    private String wanted;

    private void want(Intent intent) { if ((intent.getFlags() & Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) == 0) wanted = intent.getStringExtra("play"); }

    @Override protected void onNewIntent(Intent intent) { super.onNewIntent(intent); want(intent); }

    private void quick() {
        boolean dr = "deltarune".equals(wanted), go = wanted != null && !inGame && !busy && !lively.isStarting() && store.has(dr);
        wanted = null; // while a game is open, the app only comes to the front
        if (!go) return;
        home();
        deltarune = dr;
        open(pages::home);
        Game.Run run = new Game.Run();
        run.deltarune = dr;
        begin(run);
    }

    /** Once for each copy of UNDERTALE, unless the app brought its look along. Raise the number when extras_look.c makes something new. */
    private void makeLook() {
        File data = store.data(false), out = new File(getCacheDir(), "Look");
        String wanted = "4 " + data.length();
        if (!data.isFile() || art.cameAlong || busy || wanted.equals(store.prefs.getString("look.from", ""))) return;
        lookWaits = !front || !drawing || !gl.getHolder().getSurface().isValid(); // nothing can be drawn now: again when it can
        if (lookWaits) return;
        store.set("look.from", wanted); // also when it fails: the app then keeps its own instead of trying at every start
        Store.delete(out);
        out.mkdirs();
        busy = true;
        TextView[] progress = new TextView[1];
        open(() -> {
            Page page = new Page(this, "ONE MOMENT", "cave", false).box(null).text("Making buttons and backgrounds from your UNDERTALE.", Art.WHITE);
            progress[0] = page.line("0%", null, null, true, () -> {});
            return page;
        });
        gl.queueEvent(() -> game.makeLook(data, out, percent -> runOnUiThread(() -> {
            if (percent >= 0 && percent < 100) { progress[0].setText(percent + "%"); return; }
            File[] made = out.listFiles();
            if (percent == 100 && made != null) {
                art.folder().mkdirs();
                for (File file : made) if (file.getName().startsWith("game_")) try (InputStream in = new FileInputStream(file); OutputStream to = new FileOutputStream(new File(art.folder(), file.getName().substring(5)))) {
                    GameZip.copy(in, to, null);
                } catch (IOException e) { android.util.Log.w("Look", e); }
                art.reload();
            }
            android.util.Log.i("Look", "made " + (made == null ? 0 : made.length) + ", " + percent);
            Store.delete(out);
            busy = false;
            back();
            pictures.makeIfNeeded();
        })));
    }

    private boolean adding; // to DELTARUNE

    private boolean fireTv() { return getPackageManager().hasSystemFeature("amazon.hardware.fire_tv"); }

    /** A Fire TV has no file picker, and other televisions have a stand-in that only says so. */
    private boolean canChoose() {
        android.content.ComponentName picker = new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*").resolveActivity(getPackageManager());
        return picker != null && !(tv && (fireTv() || picker.getPackageName().contains("stubs")));
    }

    /** A television without a picker gets its files over the network. */
    private boolean overNetwork() {
        if (!tv || canChoose()) return false;
        tvFiles.open();
        return true;
    }

    /** After games came over the network. */
    void gamesCame() {
        root.post(() -> { refreshIfIdle(); makeLook(); pictures.makeIfNeeded(); });
    }

    void pickGame(boolean dr) {
        adding = dr;
        // Without a file picker the app takes the zips from its own folder on the shared storage.
        if (!canChoose()) {
            File own = getExternalFilesDir(null);
            File[] zips = own == null ? null : own.listFiles((dir, name) -> name.toLowerCase(Locale.ROOT).endsWith(".zip") && name.toLowerCase(Locale.ROOT).contains("deltarune") == dr);
            if (zips == null || zips.length == 0) { if (!overNetwork()) say("This device has no app to choose files with. Copy the zip here first, with " + (dr ? "DELTARUNE" : "UNDERTALE") + " in its name, then choose this again:\n" + own); return; }
            ArrayList<Uri> files = new ArrayList<>();
            for (File zip : zips) files.add(Uri.fromFile(zip));
            addGames(files);
            return;
        }
        ask(new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*").putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true), 3);
    }

    void pickFan() {
        if (canChoose()) { ask(new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*").putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true), 7); return; }
        File own = getExternalFilesDir("Fan fights");
        File[] zips = own == null ? null : own.listFiles((dir, name) -> name.toLowerCase(Locale.ROOT).endsWith(".zip"));
        if (zips == null || zips.length == 0) { say("This device has no app to choose files with. Copy the zip here first, then choose this again:\n" + own); return; }
        ArrayList<Uri> files = new ArrayList<>();
        for (File zip : zips) files.add(Uri.fromFile(zip));
        addFans(files);
    }

    private void addFans(ArrayList<Uri> files) {
        work("Adding the fight.", 0, more -> {
            StringBuilder names = new StringBuilder();
            for (Uri file : files) try (InputStream in = getContentResolver().openInputStream(file)) { names.append(names.length() > 0 ? ", " : "").append(store.addFan(in, more).name); }
            return "Ready: " + names + ".";
        });
    }

    private void addGames(ArrayList<Uri> files) {
        boolean dr = adding;
        work("Adding " + (dr ? "DELTARUNE." : "UNDERTALE."), 0, more -> {
            for (Uri file : files) try (InputStream in = getContentResolver().openInputStream(file)) { store.addGame(in, dr, more); }
            if (!dr) return "UNDERTALE is ready. You can delete the file you picked.";
            return "DELTARUNE has these chapters now: " + store.chapters() + ". You can delete the files you picked.";
        });
    }

    // ===[ Pages ]===

    void home() {
        stack.clear();
        places.clear();
        deltarune = false;
        open(pages::chooser);
    }

    void open(Builder builder) {
        if (tv && page != null && !stack.isEmpty()) places.put(stack.get(stack.size() - 1), page.place());
        stack.add(builder);
        show(true);
    }

    /** Builds the page on top again, for instance after something on it changed. */
    void refresh() { show(false); }

    /** The page that is being built was there before. */
    boolean again;

    void refreshIfIdle() { if (!busy && !stack.isEmpty()) refresh(); }

    private void show(boolean top) {
        tvFiles.leftUnless(stack.isEmpty() ? null : stack.get(stack.size() - 1));
        int scroll = !top && page != null ? page.scroll.getScrollY() : 0, place = !top && page != null ? page.place() : -1;
        if (top && page != null) page.left.run();
        menus.removeAllViews();
        page = null;
        if (stack.isEmpty()) return;
        Builder builder = stack.get(stack.size() - 1);
        again = !top;
        page = builder.build();
        again = false;
        if (top && places.containsKey(builder)) place = places.remove(builder);
        page.place(place);
        menus.addView(page, new FrameLayout.LayoutParams(-1, -1));
        Page now = page;
        now.post(() -> { now.scroll.scrollTo(0, scroll); if (now.first != null && !now.isInTouchMode()) now.first.requestFocus(); });
        music.update();
    }

    void back() {
        if (busy || lively.isStarting()) return;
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
        if (!new_.isEmpty()) say("Achievement: " + new_.get(0) + (award.equals("ut_tapper") ? "\nThe rainbow soul is yours." : ""));
    }

    void settingsChanged() {
        gl.queueEvent(game::applySettings);
        music.update();
        pad.layoutGame();
    }

    // ===[ Playing ]===

    /** From a button of the menus, with the heart falling into its place first. */
    void begin(Game.Run run) {
        if (tv && !store.on("tv.keys.seen")) { open(() -> pages.remote(run)); return; }
        android.graphics.RectF there = null;
        if (run.deltarune && run.battles == null && run.fan == null) { // beside "Yes" on the game's first screen, 18 of 640x480 pixels wide
            pad.layoutGame();
            float unit = pad.game.width() / 640;
            there = new android.graphics.RectF(pad.game.left + 269 * unit, pad.game.top + 268 * unit, pad.game.left + 287 * unit, pad.game.top + 286 * unit);
        }
        lively.battle(run.deltarune, page == null ? null : page.heart(), there, () -> play(run));
    }

    void play(Game.Run run) {
        stack.clear();
        menus.removeAllViews();
        page = null;
        inGame = true;
        playedNow = 0;
        deltarune = run.deltarune;
        fan = run.fan != null;
        if (!fan) discord.playing(run.deltarune, run.battles != null);
        if (fan && run.fan.isPage()) {
            web = new WebFight(this, run.fan.folder(store.games()));
            root.addView(web, 1, new FrameLayout.LayoutParams(1, 1)); // between the picture and the buttons
            web.post(web.keys);
            music.update(); // it stops
        }
        pad.area = run.deltarune ? store.number("lastLook", 6) : store.number("lastArea", 1);
        loading(web == null); // the page says how far it is
        pad.layoutGame();
        if (web == null) gl.queueEvent(() -> game.run = run);
        resume();
    }

    /** Instead of the engine, for a fan fight that is a page. */
    WebFight web;

    void loading(boolean on) { loading.setVisibility(on ? View.VISIBLE : View.GONE); }

    void pictureChanged(android.graphics.Rect picture) {
        game.picture = new android.graphics.Rect(picture);
        if (web != null) {
            FrameLayout.LayoutParams at = new FrameLayout.LayoutParams(picture.width(), picture.height());
            at.leftMargin = picture.left;
            at.topMargin = picture.top;
            web.setLayoutParams(at);
        }
        gl.requestRender();
    }

    // Always this one: Android tells an earlier listener that it lost the sound to a new one, and the game would pause at once
    private final AudioManager.OnAudioFocusChangeListener otherSound = focus -> {
        android.util.Log.i("Sound", "focus " + focus);
        if (focus < 0 && inGame) pause();
    };

    void resume() {
        tvFiles.leftUnless(null);
        stack.clear();
        menus.removeAllViews();
        page = null;
        keys.clear();
        pad.layoutGame();
        getSystemService(AudioManager.class).requestAudioFocus(otherSound, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        gl.queueEvent(() -> game.setActive(true));
        playingSince = android.os.SystemClock.elapsedRealtime();
        if (web != null) web.sleep(false); else gl.setRenderMode(GLSurfaceView.RENDERMODE_CONTINUOUSLY);
        pad.requestFocus();
    }

    void pause() {
        if (!inGame || !stack.isEmpty() || pad.editing) return;
        rest();
        open(pages::pause);
    }

    private long playingSince;
    /** One of the fan fights is played. */
    private boolean fan;
    /** Seconds since the game was started. */
    int playedNow;

    private void rest() {
        if (fan) playingSince = 0; // the days and hours are of the two games
        if (playingSince != 0) {
            String of = deltarune ? "deltarune" : "undertale";
            int seconds = (int) ((android.os.SystemClock.elapsedRealtime() - playingSince) / 1000), last = store.number("stats.day." + of, 0);
            playedNow += seconds;
            store.set("stats.time." + of, store.number("stats.time." + of, 0) + seconds);
            if (last != Surprises.dayNumber()) {
                store.set("stats.days." + of, store.number("stats.days." + of, 0) + 1);
                store.set("stats.row." + of, last == Surprises.dayNumber() - 1 ? store.number("stats.row." + of, 0) + 1 : 1);
            }
            store.set("stats.day." + of, Surprises.dayNumber());
            playingSince = 0;
        }
        if (web != null) web.sleep(true);
        pad.letGo();
        keys.clear();
        fastKey = fastAxis = false;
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

    void quit() { if (web != null) left(null, null); else gl.queueEvent(() -> game.leave(null, null)); }

    /** The game ended, by itself or not. */
    void left(String error, String result) {
        boolean dojo = game.run != null && game.run.battles != null, dr = deltarune;
        inGame = false;
        loading(false);
        rest();
        if (web != null) {
            root.removeView(web);
            web.destroy();
            web = null;
        }
        discord.playing(null, false);
        gl.queueEvent(() -> game.run = null);
        gl.requestRender();
        home();
        deltarune = dr;
        stack.add(pages::home);
        if (dojo && error == null) stack.add(pages::dojo);
        if (fan) stack.add(pages::fanFights);
        fan = false;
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
        android.graphics.Bitmap picture = null;
        for (int i = 0; titles.size() == 1 && i < store.awards.length(); i++) if (store.awards.optJSONObject(i).optString("title").equals(titles.get(0))) picture = pictures.get(store.awards.optJSONObject(i).optString("id"));
        toast(titles.size() > 3 ? "Achievements" : "Achievement", titles.size() > 3 ? titles.size() + " new ones, see the menu" : String.join("\n", titles), picture);
    }

    void toast(String heading, String text, android.graphics.Bitmap picture) {
        toast.setText(heading + "\n" + text);
        int side = (int) (14 * getResources().getDisplayMetrics().density);
        android.graphics.drawable.BitmapDrawable beside = picture == null ? null : new android.graphics.drawable.BitmapDrawable(getResources(), picture);
        if (beside != null) { beside.setFilterBitmap(false); beside.setBounds(0, 0, 3 * side, 3 * side); }
        toast.setCompoundDrawables(beside, null, null, null);
        toast.setCompoundDrawablePadding(side);
        toast.setPadding(side, side, side, side);
        toast.setBackground(new Page(this, "", null, true).new Frame(Art.WHITE, 0xFF000000));
        toast.animate().cancel();
        toast.setAlpha(1);
        toast.animate().alpha(0).setStartDelay(3200).setDuration(300);
    }

    // ===[ Photos ]===

    void photo() {
        File file = new File(getCacheDir(), "photo.png");
        file.delete();
        gl.queueEvent(() -> {
            boolean good = game.photo(file);
            runOnUiThread(() -> {
                android.graphics.Bitmap picture = good ? android.graphics.BitmapFactory.decodeFile(file.getPath()) : null;
                if (picture == null) say("That did not work. Try it at another moment."); else open(() -> pages.photo(picture, Art.line(pad.area)));
            });
        });
    }

    private android.graphics.Bitmap photo;

    void savePhoto(android.graphics.Bitmap picture, boolean share) {
        String name = "Photo " + new java.text.SimpleDateFormat("yyyy-MM-dd HH-mm-ss", Locale.ROOT).format(new Date()) + ".png";
        if (Build.VERSION.SDK_INT < 29) { // needs no permission
            photo = picture;
            ask(new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("image/png").putExtra(Intent.EXTRA_TITLE, name), 5);
            return;
        }
        ContentValues about = new ContentValues();
        about.put("_display_name", name);
        about.put("mime_type", "image/png");
        about.put("relative_path", "Pictures/" + (deltarune ? "DELTARUNE" : "UNDERTALE"));
        Uri uri = getContentResolver().insert(android.provider.MediaStore.Images.Media.EXTERNAL_CONTENT_URI, about);
        if (uri == null || !write(picture, uri)) { say("The photo could not be saved."); return; }
        if (!share) say("Saved in your pictures.");
        else startActivity(Intent.createChooser(new Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), null));
    }

    private boolean write(android.graphics.Bitmap picture, Uri uri) {
        try (OutputStream out = getContentResolver().openOutputStream(uri)) { return picture.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, out); } catch (IOException e) { return false; }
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
        showControls();
        pad.layoutGame();
        stack.addAll(before);
        show(true);
    }

    // ===[ Input ]===

    /** Fingers bring the touch controls back after a controller hid them. */
    void touched() {
        if (!padUsed) return;
        padUsed = false;
        showControls();
    }

    private void padInput() {
        if (padUsed || !touch) return;
        padUsed = true;
        showControls();
    }

    void showControls() {
        pad.controls = touch && store.on("controls.touch", true) && !(padUsed && store.on("controls.hide", true));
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

    @Override public boolean dispatchTouchEvent(MotionEvent event) {
        lively.touched = System.currentTimeMillis();
        return lively.isStarting() || super.dispatchTouchEvent(event);
    }

    /** A, B, X, Y and L1 of a controller, and what they do in a game: 0 Z, 1 X, 2 C, 3 fast-forward, 4 nothing. The menus always take A and B. */
    static final int[] BUTTONS = { KeyEvent.KEYCODE_BUTTON_A, KeyEvent.KEYCODE_BUTTON_B, KeyEvent.KEYCODE_BUTTON_X, KeyEvent.KEYCODE_BUTTON_Y, KeyEvent.KEYCODE_BUTTON_L1 }, ACTIONS = { 0, 1, 2, 2, 4 };

    @Override public boolean dispatchKeyEvent(KeyEvent event) {
        lively.touched = System.currentTimeMillis();
        if (lively.isStarting() && !event.isSystem()) return true;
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
        if (tv && code == KeyEvent.KEYCODE_MEDIA_REWIND) code = KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE; // cancel, as play/pause
        int key = 0;
        for (int i = 0; i < BUTTONS.length; i++) if (code == BUTTONS[i]) {
            int action = store.number("controls.button" + i, ACTIONS[i]);
            if (action == 3) fastKey = down;
            else if (action < 3 && event.getRepeatCount() == 0) keys.set(new int[] { Keys.Z, Keys.X, Keys.C }[action], down, source + "-" + i); // two buttons may be the same key
            return true;
        }
        switch (code) {
            case KeyEvent.KEYCODE_DPAD_LEFT: key = Keys.LEFT; break;
            case KeyEvent.KEYCODE_DPAD_UP: key = Keys.UP; break;
            case KeyEvent.KEYCODE_DPAD_RIGHT: key = Keys.RIGHT; break;
            case KeyEvent.KEYCODE_DPAD_DOWN: key = Keys.DOWN; break;
            // A remote control has no more than these: OK, play/pause and menu are Z, X and C.
            case KeyEvent.KEYCODE_DPAD_CENTER: case KeyEvent.KEYCODE_ENTER: case KeyEvent.KEYCODE_NUMPAD_ENTER: key = Keys.Z; break;
            case KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE: case KeyEvent.KEYCODE_SHIFT_LEFT: case KeyEvent.KEYCODE_SHIFT_RIGHT: key = Keys.X; break;
            case KeyEvent.KEYCODE_BUTTON_START: case KeyEvent.KEYCODE_MENU:
            case KeyEvent.KEYCODE_CTRL_LEFT: case KeyEvent.KEYCODE_CTRL_RIGHT: key = Keys.C; break;
            case KeyEvent.KEYCODE_Z: if (!typing) key = Keys.Z; break;
            case KeyEvent.KEYCODE_X: if (!typing) key = Keys.X; break;
            case KeyEvent.KEYCODE_C: if (!typing) key = Keys.C; break;
            case KeyEvent.KEYCODE_BUTTON_R1: case KeyEvent.KEYCODE_BUTTON_R2: case KeyEvent.KEYCODE_MEDIA_FAST_FORWARD: case KeyEvent.KEYCODE_TAB: fastKey = down; return true;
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
        fastAxis = Math.max(event.getAxisValue(MotionEvent.AXIS_RTRIGGER), event.getAxisValue(MotionEvent.AXIS_GAS)) > 0.4f;
        return true;
    }

    // ===[ Saves in and out ]===

    /** A television may have nothing to choose files with. */
    private void ask(Intent intent, int request) {
        try { startActivityForResult(intent, request); } catch (ActivityNotFoundException e) { say("This device has no app to choose files with."); }
    }

    void web(String page) {
        try { startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(page))); } catch (ActivityNotFoundException e) { say("This device has no browser. The page is:\n" + page); }
    }

    void pickExport() {
        if (overNetwork()) return;
        ask(new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("application/zip")
            .putExtra(Intent.EXTRA_TITLE, (deltarune ? "DELTARUNE" : "UNDERTALE") + " saves.zip"), 1);
    }

    void pickImport() { if (!overNetwork()) ask(new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*").putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true), 2); }

    void pickReport() {
        if (overNetwork()) return;
        ask(new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("text/plain").putExtra(Intent.EXTRA_TITLE, "Undertale report.txt"), 6);
    }

    /** The app's own log, and how it ended before. No saves, and nothing goes anywhere by itself. */
    String report() throws IOException {
        StringBuilder text = new StringBuilder("0." + updates.version() + ", Android " + Build.VERSION.RELEASE + ", " + Build.MANUFACTURER + " " + Build.MODEL + ", " + String.join(" ", Build.SUPPORTED_ABIS) + "\n\n");
        if (Build.VERSION.SDK_INT >= 30) for (android.app.ApplicationExitInfo end : getSystemService(android.app.ActivityManager.class).getHistoricalProcessExitReasons(null, 0, 5)) {
            text.append(new Date(end.getTimestamp())).append(": reason ").append(end.getReason()).append(", status ").append(end.getStatus()).append(", ").append(end.getDescription()).append("\n");
            if (end.getReason() == android.app.ApplicationExitInfo.REASON_CRASH_NATIVE || end.getTraceInputStream() == null) continue; // not text
            try (InputStream in = end.getTraceInputStream()) { text.append(new String(Store.read(in), java.nio.charset.StandardCharsets.UTF_8)).append("\n"); }
        }
        try (InputStream in = new ProcessBuilder("logcat", "-d", "-v", "time", "-t", "3000").redirectErrorStream(true).start().getInputStream()) {
            return text + "\n" + new String(Store.read(in), java.nio.charset.StandardCharsets.UTF_8);
        }
    }

    private int modKind;

    void pickMod(int kind) {
        modKind = kind;
        if (overNetwork()) return;
        ask(new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*"), 4);
    }

    private static ArrayList<Uri> chosen(Intent data) {
        ArrayList<Uri> files = new ArrayList<>();
        if (data.getClipData() != null) for (int i = 0; i < data.getClipData().getItemCount(); i++) files.add(data.getClipData().getItemAt(i).getUri());
        else if (data.getData() != null) files.add(data.getData());
        return files;
    }

    private String nameOf(Uri uri) {
        try (android.database.Cursor row = getContentResolver().query(uri, new String[] { "_display_name" }, null, null, null)) {
            return row != null && row.moveToFirst() ? row.getString(0) : "";
        }
    }

    @Override protected void onActivityResult(int request, int result, Intent data) {
        if (result != RESULT_OK || data == null) return;
        Uri uri = data.getData();
        if (request == 3) { addGames(chosen(data)); return; }
        if (request == 7) { addFans(chosen(data)); return; }
        if (request == 4 && uri != null) {
            int kind = modKind;
            work("Looking at the mod.", 0, more -> {
                try (InputStream in = getContentResolver().openInputStream(uri)) { store.addMod(kind, in, more); }
                return "The mod is in.";
            });
            return;
        }
        try {
            Saves saves = store.saves(deltarune);
            if (request == 1) {
                try (OutputStream out = getContentResolver().openOutputStream(uri)) { saves.pack(out); }
                say("Your saves are in that file now.");
            } else if (request == 6) {
                try (OutputStream out = getContentResolver().openOutputStream(uri)) { out.write(report().getBytes(java.nio.charset.StandardCharsets.UTF_8)); }
                say("The report is in that file now.");
            } else if (request == 5) say(photo != null && write(photo, uri) ? "Saved." : "The photo could not be saved.");
            else {
                HashMap<String, byte[]> found = new HashMap<>();
                for (Uri file : chosen(data)) try (InputStream in = getContentResolver().openInputStream(file)) { saves.take(nameOf(file), in, found); }
                saves.add(found);
                pages.imported();
                refresh();
                say("Imported " + found.size() + (found.size() == 1 ? " file." : " files.") + " The saves from before are under Backups.");
            }
        } catch (IOException | RuntimeException e) { say("That did not work: " + e.getMessage()); }
    }

    // ===[ Android ]===

    @Override protected void onSaveInstanceState(Bundle state) {
        super.onSaveInstanceState(state);
        state.putBoolean("deltarune", deltarune);
        state.putBoolean("adding", adding);
        state.putInt("modKind", modKind);
    }

    @Override protected void onResume() {
        super.onResume();
        front = true;
        root.post(() -> { if (drawing) canDraw(); updates.ask(); });
        discord.front(true);
        gl.onResume();
        music.update();
    }

    @Override protected void onPause() {
        front = false;
        tvFiles.leftUnless(null);
        if (tv && !stack.isEmpty() && page != null && "SEND FILES".equals(page.getTag())) back(); // its server is gone
        discord.front(false);
        if (!tv) pictures.quickStarts(pages);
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

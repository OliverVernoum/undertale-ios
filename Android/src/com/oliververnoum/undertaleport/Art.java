package com.oliververnoum.undertaleport;

import android.content.res.AssetManager;
import android.graphics.*;
import java.io.*;
import java.util.HashMap;

/** Pictures and letters from the player's own game (assets/art), with plain drawn ones where there are none. */
final class Art {
    static final int WHITE = 0xFFFFFFFF, YELLOW = 0xFFFFD640, ORANGE = 0xFFFF8C1E, GREY = 0xFFAAAAAA, RED = 0xFFF01838;
    // HandheldView.swift has the same
    private static final int[] LINES = {
        0x965C9C, 0x6882B2, 0x5862BE, 0xBC542E, 0x3A84CE, 0x929296, 0x4A887C,
        0xE0A43C, 0x6C6CBC, 0x4870DE, 0xC82C68, 0x8E8EC4, 0x34CC8C, 0x3494D8, 0xD43864,
        0xCE3E4A, 0xDE5C8E, 0xAA7442, 0x5C74E6, 0x8860CE, 0x3A58CE, 0xBA56C4, 0x8E5CA8, 0xCC4E3C, 0xA8A0D6,
    };
    static int line(int area) { return 0xFF000000 | LINES[Math.min(Math.max(area, 1), LINES.length) - 1]; }

    private final AssetManager assets;
    private final File walls, kept;
    private final HashMap<String, Bitmap> cache = new HashMap<>();
    final Typeface font, titleFont;

    Art(AssetManager assets, File walls, File kept) {
        this.assets = assets;
        this.kept = kept;
        keep();
        this.walls = walls;
        walls.mkdirs();
        Typeface own = Typeface.createFromAsset(assets, "PixelType.ttf");
        font = face("art/main.ttf", own);
        titleFont = face("art/title.ttf", font);
    }

    private Typeface face(String name, Typeface otherwise) {
        File own = new File(kept.getParentFile(), name);
        try { return own.isFile() ? Typeface.createFromFile(own) : Typeface.createFromAsset(assets, name); } catch (RuntimeException e) { return otherwise; }
    }

    /** The look of the player's game stays when an update comes without it. */
    private void keep() {
        try {
            for (String name : assets.list("art")) {
                File file = new File(kept, name);
                byte[] bytes;
                try (InputStream in = assets.open("art/" + name)) { bytes = Store.read(in); }
                if (file.length() == bytes.length) continue;
                kept.mkdirs();
                try (OutputStream out = new FileOutputStream(file)) { out.write(bytes); }
            }
        } catch (IOException e) { android.util.Log.w("Art", e); } // drawn ones do too
    }

    File wallFile(int area) { return new File(walls, area + ".png"); }
    void forget(String name) { cache.remove(name); }

    /** `area` 0 = the ordinary one. Null if there is none. */
    Bitmap get(String name, int area) {
        String key = area > 0 ? name + "_area" + area : name;
        if (cache.containsKey(key)) return cache.get(key);
        Bitmap found = null;
        if (area > 7 && name.equals("wall")) found = BitmapFactory.decodeFile(wallFile(area).getPath(), options());
        else if (area > 7) found = tinted(name, area);
        else found = load(key);
        if (found == null && area > 0 && !name.equals("wall")) found = get(name, 0);
        cache.put(key, found);
        return found;
    }

    private static BitmapFactory.Options options() {
        BitmapFactory.Options options = new BitmapFactory.Options();
        options.inScaled = false;
        options.inMutable = true;
        return options;
    }

    private Bitmap load(String name) {
        return BitmapFactory.decodeFile(new File(kept, name + ".png").getPath(), options());
    }

    /** The grey one of New Home in DELTARUNE's colour. */
    private Bitmap tinted(String name, int area) {
        Bitmap bitmap = load(name + "_area6");
        if (bitmap == null) return null;
        int from = LINES[5], to = line(area);
        for (int y = 0; y < bitmap.getHeight(); y++) for (int x = 0; x < bitmap.getWidth(); x++) {
            int p = bitmap.getPixel(x, y), alpha = Color.alpha(p);
            if (alpha == 255 && Math.abs(Color.red(p) - (from >> 16)) < 8 && Math.abs(Color.green(p) - (from >> 8 & 255)) < 8) bitmap.setPixel(x, y, to);
            else if (alpha > 0 && alpha < 255) // the see-through inside
                bitmap.setPixel(x, y, Color.argb(alpha, Color.red(to) / 5, Color.green(to) / 5, Color.blue(to) / 5));
        }
        return bitmap;
    }

    /** The heart in a colour of the wardrobe; 0 = as it is. */
    Bitmap heart(int rgb) {
        String key = "heart" + rgb;
        Bitmap known = cache.get(key);
        if (known != null) return known;
        Bitmap heart = load("cursor_heart");
        if (heart == null) {
            String[] rows = { "0110110", "1111111", "1111111", "1111111", "0111110", "0011100", "0001000" };
            heart = Bitmap.createBitmap(8, 8, Bitmap.Config.ARGB_8888);
            for (int y = 0; y < 7; y++) for (int x = 0; x < 7; x++) if (rows[y].charAt(x) == '1') heart.setPixel(x, y, RED);
        }
        if (rgb != 0) for (int y = 0; y < heart.getHeight(); y++) for (int x = 0; x < heart.getWidth(); x++)
            if (Color.alpha(heart.getPixel(x, y)) > 128) heart.setPixel(x, y, 0xFF000000 | rgb);
        cache.put(key, heart);
        return heart;
    }

    static int rainbow() { return Color.HSVToColor(new float[] { System.currentTimeMillis() / 100 % 30 * 12, 0.8f, 1 }) & 0xFFFFFF; }
}

package com.oliververnoum.undertaleport;

import android.annotation.SuppressLint;
import android.graphics.Color;
import android.webkit.*;
import java.io.*;

/** WebFight.swift: a fan fight that is a page, with its engine and files in its folder. Nothing comes from the internet. */
@SuppressLint({ "SetJavaScriptEnabled", "ViewConstructor" })
final class WebFight extends WebView {
    private static final String HOME = "https://fight.local/";
    private final File folder;
    private final MainActivity main;
    private boolean asleep, started;

    WebFight(MainActivity main, File folder) {
        super(main);
        this.main = main;
        this.folder = folder;
        setBackgroundColor(Color.BLACK);
        setFocusable(false);
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);
        WebSettings settings = getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        settings.setMediaPlaybackRequiresUserGesture(false);
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        addJavascriptInterface(new Object() {
            @JavascriptInterface public void say(String what) { main.runOnUiThread(() -> heard(what)); }
        }, "fightHost");
        setWebViewClient(new WebViewClient() {
            @Override public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest request) {
                String address = request.getUrl().toString(), name = request.getUrl().getLastPathSegment();
                if (address.startsWith(HOME) && name != null && FanFight.isOfPage(name)) try {
                    String type = name.endsWith(".html") ? "text/html" : name.endsWith(".js") ? "text/javascript" : name.endsWith(".wasm") ? "application/wasm" : "application/octet-stream";
                    return new WebResourceResponse(type, null, new FileInputStream(new File(WebFight.this.folder, name)));
                } catch (IOException e) { android.util.Log.w("WebFight", e); }
                return new WebResourceResponse("text/plain", null, 404, "Not here", null, new ByteArrayInputStream(new byte[0]));
            }
            @Override public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) { return true; }
            @Override public boolean onRenderProcessGone(WebView view, RenderProcessGoneDetail detail) { heard("error: Android stopped the fight, it may have run out of memory."); return true; }
        });
        loadUrl(HOME + "index.html");
    }

    private void heard(String what) {
        if (main.web != this) return;
        android.util.Log.i("WebFight", what);
        if (what.equals("started")) {
            started = true;
            main.loading(false);
            sleep(asleep);
        } else main.left(what.equals("ended") ? null : what, null);
    }

    void key(int key, boolean down) { if (started) evaluateJavascript("key(" + key + ", " + down + ")", null); }

    void sleep(boolean on) {
        asleep = on;
        if (started) evaluateJavascript("sleep(" + on + ")", null);
    }

    /** As often as the fight makes a picture, so that it sees every tap. */
    final Runnable keys = new Runnable() {
        @Override public void run() {
            if (main.web != WebFight.this) return;
            if (!asleep) main.keys.flush(WebFight.this::key);
            postDelayed(this, 33);
        }
    };
}

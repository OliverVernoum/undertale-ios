package com.oliververnoum.undertaleport;

import android.app.PendingIntent;
import android.content.*;
import android.content.pm.PackageInstaller;
import android.os.Build;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.security.*;
import org.json.*;

/** Looks for a newer app on GitHub, see release.sh, and hands it to Android. Android itself refuses one that was signed with another key. */
final class Updates {
    private static final String HOME = "https://raw.githubusercontent.com/OliverVernoum/undertale-ios/android-app/";
    private static final String DONE = "com.oliververnoum.undertaleport.INSTALL";

    private final MainActivity main;
    private final String home;

    Updates(MainActivity main) {
        this.main = main;
        String test = main.store.asset("update-url.txt").trim(); // only in the build for the emulator
        home = test.isEmpty() ? HOME : test;
        BroadcastReceiver receiver = new BroadcastReceiver() {
            @Override public void onReceive(Context context, Intent intent) { answer(intent); }
        };
        if (Build.VERSION.SDK_INT >= 33) main.registerReceiver(receiver, new IntentFilter(DONE), Context.RECEIVER_NOT_EXPORTED);
        else main.registerReceiver(receiver, new IntentFilter(DONE), PERMISSION, null);
    }
    // Before Android 13 a permission that only this app has keeps others from answering in Android's place
    private static final String PERMISSION = "com.oliververnoum.undertaleport.INTERNAL";

    int version() {
        try { return main.getPackageManager().getPackageInfo(main.getPackageName(), 0).versionCode; } catch (Exception e) { return 0; }
    }

    private static HttpURLConnection open(String address) throws IOException {
        HttpURLConnection connection = (HttpURLConnection) new URL(address).openConnection();
        connection.setConnectTimeout(8000);
        connection.setReadTimeout(20000);
        if (connection.getResponseCode() != 200) throw new IOException("the server said " + connection.getResponseCode());
        return connection;
    }

    /** `quietly`: says nothing unless there is one. */
    void look(boolean quietly) {
        new Thread(() -> {
            try (InputStream in = open(home + "version.json").getInputStream()) {
                JSONObject found = new JSONObject(new String(Store.read(in), StandardCharsets.UTF_8));
                int version = found.getInt("version");
                long size = found.getLong("size");
                String hash = found.getString("sha256"), notes = found.optString("notes");
                main.runOnUiThread(() -> {
                    if (version <= version()) { if (!quietly) main.say("You have the newest version, 0." + version() + "."); return; }
                    if (main.inGame || main.isBusy()) { if (!quietly) main.say("Version 0." + version + " is ready. Quit the game to get it."); return; }
                    if (quietly && main.store.number("updates.later", 0) == version) return;
                    main.store.set("updates.later", version); // asked once by itself; "Look for an update" asks again
                    main.ask("Version 0." + version + " is ready (" + Math.max(1, size / 1_000_000) + " MB).\n\n" + notes + "\n\nGames and saves stay." + allowFirst(), "Update", () ->
                        main.work("Getting version 0." + version + ". Android will ask you next.", size, more -> {
                            try { install(size, hash, more); return null; }
                            catch (IOException e) {
                                main.store.set("updates.later", 0); // it was not declined
                                return "The update did not arrive: " + e.getMessage() + "\n\nYour version stays as it is. Settings, Look for an update tries again.";
                            }
                        }));
                });
            } catch (IOException | JSONException e) {
                if (!quietly) main.runOnUiThread(() -> main.say("Could not look for updates: " + e.getMessage()));
            }
        }, "updates").start();
    }

    /** A Fire TV does not lead there by itself when the installer refuses. */
    private String allowFirst() {
        if (!main.tv || Build.VERSION.SDK_INT < 26 || main.getPackageManager().canRequestPackageInstalls()) return "";
        return "\n\nThe TV has to allow it once: Settings, My Fire TV, Developer options, Install unknown apps, Undertale.";
    }

    private void install(long size, String hash, GameZip.Progress more) throws IOException {
        PackageInstaller installer = main.getPackageManager().getPackageInstaller();
        PackageInstaller.SessionParams params = new PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL);
        params.setAppPackageName(main.getPackageName());
        int id = installer.createSession(params);
        try (PackageInstaller.Session session = installer.openSession(id)) {
            MessageDigest digest;
            try { digest = MessageDigest.getInstance("SHA-256"); } catch (NoSuchAlgorithmException e) { throw new IOException(e); }
            try (InputStream in = new DigestInputStream(open(home + "app.apk").getInputStream(), digest); OutputStream out = session.openWrite("app", 0, size)) {
                GameZip.copy(in, out, more);
                session.fsync(out);
            }
            StringBuilder got = new StringBuilder();
            for (byte b : digest.digest()) got.append(String.format("%02x", b));
            if (!got.toString().equals(hash)) throw new IOException("the download is damaged. Try again in a few minutes.");
            Intent intent = new Intent(DONE).setPackage(main.getPackageName());
            session.commit(PendingIntent.getBroadcast(main, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT | (Build.VERSION.SDK_INT >= 31 ? PendingIntent.FLAG_MUTABLE : 0)).getIntentSender());
        } catch (IOException | RuntimeException e) {
            try { installer.abandonSession(id); } catch (RuntimeException gone) { /* it was given to Android already */ }
            throw e;
        }
    }

    private Intent waiting;

    /** Android's own question, which it shows only over an app that is in front. */
    void ask() {
        if (waiting == null) return;
        main.startActivity(waiting);
        waiting = null;
    }

    private void answer(Intent intent) {
        int status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE);
        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            Intent question = intent.getParcelableExtra(Intent.EXTRA_INTENT);
            waiting = question;
            if (main.front) ask();
        } else if (status != PackageInstaller.STATUS_SUCCESS && status != PackageInstaller.STATUS_FAILURE_ABORTED)
            main.say("The update was not installed: " + intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE));
    }
}

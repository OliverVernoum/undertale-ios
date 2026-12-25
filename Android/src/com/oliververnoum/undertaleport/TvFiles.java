package com.oliververnoum.undertaleport;

import android.os.StatFs;
import android.view.WindowManager;
import android.widget.TextView;
import java.io.*;
import java.util.*;

/** Files over the home network, for a television: the screen that shows the address and the code, and what is done with what arrives. See Receive. */
final class TvFiles implements Receive.Handler {
    private static final int PORT = 8123;

    private final MainActivity main;
    private Receive server;
    private MainActivity.Builder screen;
    private TextView state;
    private String said = "";
    private boolean games;
    private final Set<Boolean> backedUp = new HashSet<>();

    TvFiles(MainActivity main) { this.main = main; }

    void open() {
        if (server != null) return;
        try { server = new Receive(PORT, this); } catch (IOException e) { main.say("This could not be started: " + e.getMessage()); return; }
        said = "";
        backedUp.clear();
        main.getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        main.open(screen = this::page);
    }

    private Page page() {
        Page page = new Page(main, "SEND FILES", "cave", main.inGame).box(null);
        String address = Receive.address();
        if (server == null) page.text("This was closed. Go back and open it again.", Art.WHITE);
        else if (address == null) page.text("This TV is not on a network. Connect it to your Wi-Fi and open this again.", Art.WHITE);
        else {
            page.text("On a computer or phone on the same Wi-Fi, open this in the browser:", Art.WHITE).text("http://" + address + ":" + server.port(), Art.YELLOW)
                .text("Then type this code:", Art.WHITE).text(server.code, Art.YELLOW);
            state = page.status(said.isEmpty() ? "Waiting…" : said);
        }
        page.note("Only while this screen is open, and only with the code. Nothing goes to the internet.");
        page.setTag("SEND FILES");
        return page.end("Done");
    }

    /** Whenever another screen comes, or the app is left. */
    void leftUnless(MainActivity.Builder top) {
        if (server == null || top == screen) return;
        server.close();
        server = null;
        screen = null;
        main.getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        if (!games) return;
        games = false;
        main.gamesCame();
    }

    private void tell(String text) {
        main.runOnUiThread(() -> {
            said = text;
            if (state != null) state.setText(text);
        });
    }

    @Override public long limit(String kind) {
        long free = new StatFs(main.getFilesDir().getPath()).getAvailableBytes() - 100_000_000L;
        switch (kind) {
            case "undertale": case "deltarune": return Math.min(4_000_000_000L, free);
            case "saves-undertale": case "saves-deltarune": return Math.min(30_000_000L, free);
            case "mod0": case "mod1": case "mod2": return Math.min(500_000_000L, free);
            case "mod3": return Math.min(20_000_000L, free);
            default: return -1;
        }
    }

    @Override public String take(String kind, String name, InputStream body, long length) throws IOException {
        if (main.inGame) throw new IOException("A game is running. Quit it first.");
        InputStream counted = new FilterInputStream(body) {
            private long got, shown = -1;
            @Override public int read(byte[] to, int from, int most) throws IOException {
                int n = super.read(to, from, most);
                if (n > 0 && (got += n) * 100 / length != shown) tell("Receiving: " + (shown = got * 100 / length) + "%");
                return n;
            }
        };
        try {
            String answer;
            if (kind.equals("undertale") || kind.equals("deltarune")) {
                if (!name.toLowerCase(Locale.ROOT).endsWith(".zip")) throw new IOException("This wants a zip.");
                boolean dr = kind.equals("deltarune");
                GameZip.add(counted, main.store.folder(dr), dr, part -> Engine.probe(part.getPath()), null);
                games = true;
                answer = dr ? "DELTARUNE has these chapters now: " + main.store.chapters() + "." : "UNDERTALE is ready.";
            } else if (kind.startsWith("saves-")) {
                boolean dr = kind.endsWith("deltarune");
                Saves saves = main.store.saves(dr);
                HashMap<String, byte[]> found = new HashMap<>();
                saves.take(name, counted, found);
                saves.add(found, !backedUp.contains(dr)); // one backup for all that are sent now
                backedUp.add(dr);
                answer = "Imported " + found.size() + (found.size() == 1 ? " file." : " files.") + " The saves from before are under Backups.";
            } else {
                if (!main.store.has(false)) throw new IOException("Add UNDERTALE first.");
                main.store.addMod(kind.charAt(3) - '0', counted, null);
                main.runOnUiThread(main::settingsChanged);
                answer = "The mod is in.";
            }
            tell(answer);
            return answer;
        } catch (IOException | RuntimeException e) {
            tell("That did not work: " + e.getMessage());
            throw e;
        }
    }

    @Override public byte[] give(String what) throws IOException {
        if (what.equals("report.txt")) return main.report().getBytes(java.nio.charset.StandardCharsets.UTF_8);
        if (!what.equals("undertale.zip") && !what.equals("deltarune.zip")) return null;
        Saves saves = main.store.saves(what.startsWith("deltarune"));
        if (saves.list().isEmpty()) return null;
        ByteArrayOutputStream zip = new ByteArrayOutputStream();
        saves.pack(zip);
        return zip.toByteArray();
    }
}

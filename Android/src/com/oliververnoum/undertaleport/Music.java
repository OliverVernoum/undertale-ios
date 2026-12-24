package com.oliververnoum.undertaleport;

import java.io.File;

/** MenuMusic.swift: the song of the menus and two blips, both from the game and chosen in the wardrobe. */
final class Music {
    private final MainActivity main;
    // Only on the GL thread
    private String soundsFrom, playing, callSong; // of a phone call, in place of the menu's

    Music(MainActivity main) { this.main = main; }

    private float volume(String key) { return main.store.volume("masterVolume") * main.store.volume(key); }

    void blip(int sound) {
        if (!main.store.on("menuSounds", true)) return;
        main.gl.queueEvent(() -> { if (!Engine.isRunning() && main.front) Engine.menuSound(sound, volume("effectsVolume")); });
    }

    private String song() {
        if (callSong != null) return callSong;
        Store store = main.store;
        if (main.deltarune) {
            String file = store.worn("darkSong").optString("value");
            return file.isEmpty() ? null : new File(store.folder(true), "mus/" + file).getPath();
        }
        String file = store.worn("song").optString("value");
        File chosen = new File(store.folder(false), file);
        return (file.isEmpty() || !chosen.isFile() ? new File(store.folder(false), "mus_shop.ogg") : chosen).getPath();
    }

    /** As in phone.json, see PhoneCall in Challenge.swift: of the sounds and songs the first one the player's games have. Null hangs up. */
    void call(org.json.JSONObject call) {
        main.gl.queueEvent(() -> {
            callSong = null;
            if (call == null || Engine.isRunning() || main.inGame || !main.front) return;
            org.json.JSONArray sounds = call.optJSONArray("sounds"), songs = call.optJSONArray("songs");
            for (int i = 0; i < songs.length() && callSong == null; i++) {
                File song = new File(main.store.folder(songs.optString(i).contains("/")), songs.optString(i));
                if (song.isFile()) callSong = song.getPath();
            }
            stop(); // loading closes the device
            boolean heard = false;
            for (int i = 0; i < sounds.length() && !heard; i++) {
                String[] parts = sounds.optString(i).split(" ");
                heard = Engine.callSound((parts[0].equals("0") ? main.store.data(false) : new File(main.store.folder(true), "chapter" + parts[0] + "_windows/data.win")).getPath(), parts[1]);
            }
            now();
            android.util.Log.i("Phone", "sound " + heard + ", song " + (playing == null ? "none" : new File(playing).getName()));
            if (heard && main.store.on("menuSounds", true)) Engine.menuSound(2, volume("effectsVolume"));
        });
    }

    void update() { main.gl.queueEvent(this::now); }

    private void now() {
        if (Engine.isRunning() || main.inGame || !main.front) { stop(); return; }
        File data = main.store.data(false);
        String[] sounds = main.store.worn("sounds").optString("value").split(" ");
        boolean own = sounds.length < 2;
        String wanted = data + String.join(" ", sounds);
        if (!wanted.equals(soundsFrom) && data.isFile()) {
            stop();
            soundsFrom = wanted;
            Engine.menuSounds(data.getPath(), own ? "snd_squeak" : sounds[0], own ? "snd_select" : sounds[1]);
        }
        String song = song();
        if (song == null || !main.store.on("menuMusic", true) || !new File(song).isFile()) { if (playing != null) stop(); return; }
        if (song.equals(playing)) { Engine.menuVolume(volume("musicVolume")); return; }
        stop();
        if (Engine.menuMusic(song, volume("musicVolume"))) playing = song;
    }

    /** On the GL thread. */
    void stop() {
        playing = null;
        if (!Engine.isRunning()) Engine.menuStop();
    }
}

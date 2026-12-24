package com.oliververnoum.undertaleport;

import java.io.File;

/** MenuMusic.swift: the song of the menus and two blips, both from the game and chosen in the wardrobe. */
final class Music {
    private final MainActivity main;
    // Only on the GL thread
    private String soundsFrom, playing;

    Music(MainActivity main) { this.main = main; }

    private float volume(String key) { return main.store.volume("masterVolume") * main.store.volume(key); }

    void blip(int sound) {
        if (!main.store.on("menuSounds", true)) return;
        main.gl.queueEvent(() -> { if (!Engine.isRunning() && main.front) Engine.menuSound(sound, volume("effectsVolume")); });
    }

    private String song() {
        Store store = main.store;
        if (main.deltarune) {
            String file = store.worn("darkSong").optString("value");
            return file.isEmpty() ? null : new File(store.folder(true), "mus/" + file).getPath();
        }
        String file = store.worn("song").optString("value");
        File chosen = new File(store.folder(false), file);
        return (file.isEmpty() || !chosen.isFile() ? new File(store.folder(false), "mus_shop.ogg") : chosen).getPath();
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

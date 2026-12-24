package com.oliververnoum.undertaleport;

/** bs_bridge.h, see jni/bs_android.c. Everything on the GL thread, apart from battles, probe and unlockedTitles. */
final class Engine {
    static final int PRESENT = 0, EXIT = 1;
    static final int CHOOSE = 0, POINT = 1, DROP = 2;

    static {
        System.loadLibrary("butterscotch");
        init();
    }

    private static native void init();
    static native void newContext();
    static native int resize(int w, int h);
    static native void present(int x, int y, int w, int h, int screenW, int screenH, boolean picture);
    static native String probe(String path); // "16 UNDERTALE": its format and internal name, "" if it cannot be run
    static native boolean start(String data, String saves, int fbo);
    static native boolean startDojo(int kind, String data, String scratch, int fbo, int[] battles, int level, boolean heal);
    static native void stop();
    static native boolean isRunning();
    static native int hz();
    static native void beginFrame();
    static native int step(int w, int h, float seconds);
    static native void key(int vk, boolean down);
    static native void releaseKeys();
    static native void text(int codepoint);
    static native boolean wantsText();
    static native void tap(float x, float y, int kind);
    static native void swipe(int arrow);
    static native boolean menuOpen();
    static native void audio(boolean on);
    static native void memoryWarning();
    static native int events();
    static native String award();
    static native void awardSound();
    static native String error();
    static native boolean dojoWaiting();
    static native int dojoWon(boolean deltarune);
    static native int area();
    static native int lookArea();
    static native boolean saveWall(int area, String path);
    static native void volumes(float master, float music, float effects);
    static native void soundSpeed(int speed);
    static native void assist(int damage, boolean mercy, int run, boolean retry, boolean skip);
    static native void extras(int[] values);
    static native void options(boolean calm, int soul, int practice);
    static native void memory(boolean mapped, long budget);
    static native void awards(String list);
    static native int unlockedTitles(String saves);
    static native String[] battles(boolean deltarune);
    static native boolean menuSounds(String data, String move, String select);
    static native boolean menuMusic(String path, float volume);
    static native void menuVolume(float volume);
    static native boolean callSound(String data, String sound);
    static native void menuSound(int sound, float volume);
    static native void rules(boolean noItems);
    static native void takePhoto(String path);
    static native int photoDone();
    static native boolean lookStart(String data, String scratch, int fbo, String out);
    static native int lookStep();
    static native int makeIcons(String list, String data, String out);
    static native int probeMod(int kind, String mod, String data);
    static native void menuStop();
    static native String videoTest(String small, String large);
}

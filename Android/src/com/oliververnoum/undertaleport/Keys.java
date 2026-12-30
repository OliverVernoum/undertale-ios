package com.oliververnoum.undertaleport;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.TreeMap;

/** KeyQueue.swift: counts who holds a key, and lets each key change once in a step. */
final class Keys {
    static final int Z = 90, X = 88, C = 67, LEFT = 37, UP = 38, RIGHT = 39, DOWN = 40;

    private final TreeMap<Integer, HashSet<String>> held = new TreeMap<>();
    private ArrayList<int[]> pending = new ArrayList<>();

    synchronized void set(int key, boolean down, String source) {
        HashSet<String> sources = held.computeIfAbsent(key, k -> new HashSet<>());
        boolean before = !sources.isEmpty();
        if (down) sources.add(source); else sources.remove(source);
        if (before == !sources.isEmpty()) return;
        int queued = 0, last = -1;
        for (int i = 0; i < pending.size(); i++) if (pending.get(i)[0] == key) { queued++; last = i; }
        // Faster than the steps: without the last two edges the end is the same.
        if (queued >= 4) pending.remove(last); else pending.add(new int[] { key, down ? 1 : 0 });
    }

    /** `bits`: 1 left, 2 up, 4 right, 8 down. */
    void arrows(int bits, String source) {
        for (int i = 0; i < 4; i++) set(LEFT + i, (bits >> i & 1) != 0, source);
    }

    interface Taker { void key(int key, boolean down); }

    synchronized void flush(Taker taker) {
        HashSet<Integer> sent = new HashSet<>();
        ArrayList<int[]> later = new ArrayList<>();
        for (int[] edge : pending) if (sent.add(edge[0])) taker.key(edge[0], edge[1] == 1); else later.add(edge);
        pending = later;
    }

    synchronized void clear() {
        held.clear();
        pending.clear();
    }

    /** DPadSectors: which arrows a stick or finger means, with some reluctance to leave the ones it has. */
    static int sectors(float dx, float dy, float deadZone, int before) {
        if (Math.hypot(dx, dy) <= (before == 0 ? deadZone : deadZone * 0.75f)) return 0;
        int horizontal = dx < 0 ? 1 : 4, vertical = dy < 0 ? 2 : 8, bits = 0;
        if (Math.abs(dx) > Math.abs(dy) * ((before & horizontal) != 0 ? 0.364f : 0.4663f)) bits |= horizontal;
        if (Math.abs(dy) > Math.abs(dx) * ((before & vertical) != 0 ? 0.364f : 0.4663f)) bits |= vertical;
        return bits;
    }
}

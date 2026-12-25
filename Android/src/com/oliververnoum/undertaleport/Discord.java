package com.oliververnoum.undertaleport;

import android.content.*;
import android.content.pm.ResolveInfo;
import android.os.*;
import org.json.*;

/**
 * Shows in the Discord app of this device what is being played, on the account that is signed in there: no password, no token.
 * Discord has a closed library for this, which the licence of the engine does not go with; these are the few calls it makes to the Discord app.
 */
final class Discord implements ServiceConnection {
    /** Of the app registered at discord.com/developers. It is public. Empty = there is no switch in the settings. */
    static String id = "";
    private static final String SERVICE = "com.discord.socialsdk.rpc.IDiscordRpcService", CONNECTION = "com.discord.socialsdk.rpc.IDiscordRpcConnection", CALLBACK = "com.discord.socialsdk.rpc.IDiscordRpcCallback";
    private static final int EVERY = 20000;

    private final Context context;
    private final Store store;
    private final Handler handler;
    // Only on the handler's thread
    private IBinder connection;
    private boolean bound, ready, refused, front, dojo;
    private Boolean game; // DELTARUNE? null = in the menus
    private long since = System.currentTimeMillis();
    private String sent = "";

    Discord(Context context, Store store) {
        this.context = context;
        this.store = store;
        HandlerThread thread = new HandlerThread("Discord");
        thread.start();
        handler = new Handler(thread.getLooper());
    }

    static boolean isId(String id) { return id.matches("[0-9]{17,20}"); }

    private ResolveInfo service() { return context.getPackageManager().resolveService(new Intent(SERVICE).setPackage("com.discord"), 0); }

    boolean installed() { return service() != null; }

    /** The app came to the front or left it: nobody is shown as playing with the app in the background. */
    void front(boolean now) { handler.post(() -> { front = now; refused = false; look(); }); }

    /** `game`: DELTARUNE? null = in the menus. */
    void playing(Boolean now, boolean battles) {
        handler.post(() -> {
            if (now != game || battles != dojo) since = System.currentTimeMillis();
            game = now;
            dojo = battles;
            look();
        });
    }

    void look() { handler.removeCallbacks(tick); handler.postDelayed(tick, 500); }

    private final Runnable tick = this::tick;

    private void tick() {
        if (!front || !store.on("discord") || !isId(id)) { leave(); return; }
        handler.postDelayed(tick, EVERY); // the save says where the player is, and Discord may be started later
        if (refused) return;
        if (!bound) { bind(); return; }
        if (!ready) return;
        try {
            JSONObject activity = activity(game, dojo, game == null || dojo ? null : store.saves(game).summaries(), since);
            if (activity.toString().equals(sent)) return;
            send(activity);
            sent = activity.toString();
        } catch (RemoteException | JSONException | RuntimeException e) { lost(); }
    }

    static JSONObject activity(Boolean game, boolean dojo, java.util.List<String[]> saves, long since) throws JSONException {
        String state = "Deciding what to play", name = game == null ? "UNDERTALE / DELTARUNE" : game ? "DELTARUNE" : "UNDERTALE";
        if (dojo) state = "In the Battle Dojo";
        else if (game != null) {
            state = "Just started";
            for (String[] save : saves) if (!save[0].contains("finished")) state = (game ? save[0].split(",")[0] + ", " : "") + (save[4].isEmpty() ? "" : save[4] + ", ") + save[2];
        }
        return new JSONObject().put("name", name).put("type", 0).put("details", game == null ? "In the menus" : "Playing on Android").put("state", state).put("timestamps", new JSONObject().put("start", since));
    }

    // ===[ The Discord app ]===

    private void bind() {
        ResolveInfo found = service();
        if (found == null) return;
        try { bound = context.bindService(new Intent(SERVICE).setClassName(found.serviceInfo.packageName, found.serviceInfo.name), this, Context.BIND_AUTO_CREATE); } catch (SecurityException e) { refused = true; }
        if (!bound) unbind();
    }

    @Override public void onServiceConnected(ComponentName name, IBinder service) {
        handler.post(() -> {
            if (!bound) return;
            try {
                int discord = service().serviceInfo.applicationInfo.uid;
                Parcel answer = call(service, SERVICE, 0, data -> { data.writeLong(Long.parseLong(id)); data.writeString("1"); data.writeStrongBinder(new Callback(discord)); });
                connection = answer.readStrongBinder();
                answer.recycle();
            } catch (RemoteException | RuntimeException e) { connection = null; }
            if (connection == null) lost();
        });
    }

    @Override public void onServiceDisconnected(ComponentName name) { handler.post(this::lost); }
    @Override public void onBindingDied(ComponentName name) { handler.post(this::lost); }
    @Override public void onNullBinding(ComponentName name) { handler.post(this::lost); }

    private void send(JSONObject activity) throws RemoteException, JSONException {
        String frame = new JSONObject().put("cmd", "SET_ACTIVITY").put("nonce", java.util.UUID.randomUUID().toString())
            .put("args", new JSONObject().put("pid", android.os.Process.myPid()).put("activity", activity == null ? JSONObject.NULL : activity)).toString();
        call(connection, CONNECTION, 0, data -> data.writeString(frame)).recycle();
    }

    private void leave() {
        if (ready) try { send(null); } catch (RemoteException | JSONException | RuntimeException e) { /* it is gone, and what it showed with it */ }
        lost();
    }

    /** The next tick tries again. */
    private void lost() {
        if (connection != null) try { call(connection, CONNECTION, 1, data -> {}).recycle(); } catch (RemoteException | RuntimeException e) { /* gone already */ }
        connection = null;
        ready = false;
        sent = "";
        if (bound) unbind();
    }

    private void unbind() {
        bound = false;
        try { context.unbindService(this); } catch (IllegalArgumentException e) { /* never was bound */ }
    }

    private static Parcel call(IBinder to, String descriptor, int method, java.util.function.Consumer<Parcel> arguments) throws RemoteException {
        Parcel data = Parcel.obtain(), reply = Parcel.obtain();
        try {
            data.writeInterfaceToken(descriptor);
            arguments.accept(data);
            if (!to.transact(IBinder.FIRST_CALL_TRANSACTION + method, data, reply, 0)) throw new RemoteException("unknown call");
            reply.readException();
            return reply;
        } catch (RemoteException | RuntimeException e) { reply.recycle(); throw e; } finally { data.recycle(); }
    }

    /** What the Discord app answers, on a thread of Android. */
    private final class Callback extends Binder {
        private final int discord;

        Callback(int discord) { this.discord = discord; }

        @Override public String getInterfaceDescriptor() { return CALLBACK; }

        @Override protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) throws RemoteException {
            if (code != FIRST_CALL_TRANSACTION && code != FIRST_CALL_TRANSACTION + 1) return super.onTransact(code, data, reply, flags);
            if (getCallingUid() != discord) throw new SecurityException("not Discord");
            data.enforceInterface(CALLBACK);
            String event = "";
            if (code == FIRST_CALL_TRANSACTION) try { event = new JSONObject(data.readString()).optString("evt"); } catch (JSONException | RuntimeException e) { /* nothing for us */ }
            String now = event;
            handler.post(() -> {
                if (code != FIRST_CALL_TRANSACTION) lost();
                else if (now.equals("READY")) { ready = true; look(); }
                else if (now.equals("ERROR") && !ready) { refused = true; lost(); } // signed out there, or it does not know the ID
            });
            if (reply != null) reply.writeNoException();
            return true;
        }
    }
}

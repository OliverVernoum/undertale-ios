package com.discord;

import android.content.Intent;
import android.os.*;
import android.util.Log;

/** What the emulator has in place of the Discord app: takes the same calls as Discord.java makes and writes them to the log. */
public final class Standin extends android.app.Service {
    private static final String NAME = "com.discord.socialsdk.rpc.IDiscordRpc";

    @Override public IBinder onBind(Intent intent) {
        if (!(NAME + "Service").equals(intent.getAction())) return null;
        return new Binder() {
            @Override protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) throws RemoteException {
                if (code != 1) return super.onTransact(code, data, reply, flags);
                data.enforceInterface(NAME + "Service");
                long id = data.readLong();
                String version = data.readString();
                IBinder answers = data.readStrongBinder();
                Log.i("Standin", "open " + id + " " + version);
                reply.writeNoException();
                reply.writeStrongBinder(new Binder() {
                    @Override protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) throws RemoteException {
                        if (code != 1 && code != 2) return super.onTransact(code, data, reply, flags);
                        data.enforceInterface(NAME + "Connection");
                        Log.i("Standin", code == 2 ? "close" : "frame " + data.readString());
                        reply.writeNoException();
                        return true;
                    }
                });
                new Handler(Looper.getMainLooper()).postDelayed(() -> {
                    Parcel message = Parcel.obtain(), back = Parcel.obtain();
                    message.writeInterfaceToken(NAME + "Callback");
                    message.writeString("{\"cmd\":\"DISPATCH\",\"evt\":\"READY\",\"data\":{}}");
                    try { answers.transact(1, message, back, 0); back.readException(); Log.i("Standin", "ready"); } catch (RemoteException | RuntimeException e) { Log.i("Standin", "refused " + e); }
                }, 300);
                return true;
            }
        };
    }
}

package org.likebook.ink;
import android.app.Application; import android.content.*; import android.database.ContentObserver; import android.net.*; import android.os.*; import android.provider.Settings;
public class InkApp extends Application {
  private boolean on = true;
  @Override public void onCreate() {
    super.onCreate(); on = getSystemService(PowerManager.class).isInteractive();
    IntentFilter f = new IntentFilter(Intent.ACTION_SCREEN_ON); f.addAction(Intent.ACTION_SCREEN_OFF); f.addAction(Intent.ACTION_BOOT_COMPLETED);
    registerReceiver(new BroadcastReceiver() { public void onReceive(Context c, Intent i) { if (Intent.ACTION_BOOT_COMPLETED.equals(i.getAction())) { Sleep.next(InkApp.this, null); return; } on = Intent.ACTION_SCREEN_ON.equals(i.getAction()); Ink.applyWarm(c, on); Sleep.wifi(InkApp.this, on); if (on) Sleep.next(InkApp.this, null); } }, f);
    getContentResolver().registerContentObserver(Settings.System.getUriFor(Ink.WARM), false, new ContentObserver(new Handler()) { public void onChange(boolean s) { Ink.applyWarm(InkApp.this, on); } });
    getSystemService(ConnectivityManager.class).registerDefaultNetworkCallback(new ConnectivityManager.NetworkCallback() { @Override public void onAvailable(Network n) { Sleep.load(InkApp.this); } });
    Ink.applyWarm(this, on); Ink.applyMode(this); if (on) Sleep.wifi(this, true); // the first picture follows after start-up, when the storage is ready
  }
}

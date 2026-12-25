package org.likebook.ink;
import android.app.Application; import android.content.*; import android.database.ContentObserver; import android.os.*; import android.provider.Settings;
public class InkApp extends Application {
  private boolean on = true;
  @Override public void onCreate() {
    super.onCreate(); on = getSystemService(PowerManager.class).isInteractive();
    IntentFilter f = new IntentFilter(Intent.ACTION_SCREEN_ON); f.addAction(Intent.ACTION_SCREEN_OFF);
    registerReceiver(new BroadcastReceiver() { public void onReceive(Context c, Intent i) { on = Intent.ACTION_SCREEN_ON.equals(i.getAction()); Ink.applyWarm(c, on); } }, f);
    getContentResolver().registerContentObserver(Settings.System.getUriFor(Ink.WARM), false, new ContentObserver(new Handler()) { public void onChange(boolean s) { Ink.applyWarm(InkApp.this, on); } });
    Ink.applyWarm(this, on); Ink.applyMode(this);
  }
}

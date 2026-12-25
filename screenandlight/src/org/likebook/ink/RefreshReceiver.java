package org.likebook.ink;
import android.content.*; import android.os.SystemClock;
/** Lets reading apps ask for one full refresh: broadcast org.likebook.ink.FULL_REFRESH. Send it just before drawing. Limited to one per second. */
public class RefreshReceiver extends BroadcastReceiver {
  private static long last;
  @Override public void onReceive(Context c, Intent i) { long t = SystemClock.uptimeMillis(); if (t - last < 1000) return; last = t; Ink.fullRefreshNextFrame(c.getApplicationContext()); }
}

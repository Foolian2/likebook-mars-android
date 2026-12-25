package org.likebook.ink;
import android.content.*; import android.graphics.PixelFormat; import android.os.*; import android.provider.Settings; import android.view.*;
/** Refresh mode and warm light. The display driver reads sys.by.updatemode, init applies sys.by.warmlight. */
final class Ink {
  static final int[] MODES = {3, 17, 18, 6, 100};
  static final String[] NAMES = {"Normal", "Adaptive", "Fast", "Black and white", "Fastest (A2)"};
  static final String WARM = "boyue_warm_light", MODE = "ink_refresh_mode"; // WARM is the key Boyue's own apps use
  static final int FULL = 1;
  private static final Handler H = new Handler(Looper.getMainLooper());
  static int warm(Context c) { return Math.max(0, Math.min(255, Settings.System.getInt(c.getContentResolver(), WARM, 0))); }
  static void setWarm(Context c, int v) { Settings.System.putInt(c.getContentResolver(), WARM, v); }
  static void applyWarm(Context c, boolean on) { SystemProperties.set("sys.by.warmlight", String.valueOf(on ? warm(c) : 0)); }
  static int modeIndex(Context c) { int m = Settings.System.getInt(c.getContentResolver(), MODE, 3); for (int i = 0; i < MODES.length; i++) if (MODES[i] == m) return i; return 0; }
  static void setMode(Context c, int i) { Settings.System.putInt(c.getContentResolver(), MODE, MODES[i]); applyMode(c); }
  static void applyMode(Context c) { SystemProperties.set("sys.by.updatemode", String.valueOf(MODES[modeIndex(c)])); }
  /** For apps that ask just before drawing a page: their own frame becomes the full refresh. */
  static void fullRefreshNextFrame(final Context c) { SystemProperties.set("sys.by.updatemode", String.valueOf(FULL)); H.postDelayed(() -> applyMode(c), 450); }
  /** One full refresh: switch mode, force a new frame with a tiny overlay, then switch back. */
  static void fullRefresh(final Context c, long delay) {
    H.postDelayed(() -> {
      SystemProperties.set("sys.by.updatemode", String.valueOf(FULL));
      final WindowManager wm = c.getSystemService(WindowManager.class); final View v = new View(c); v.setBackgroundColor(0xff808080);
      WindowManager.LayoutParams p = new WindowManager.LayoutParams(2, 2, WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
          WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE | WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE, PixelFormat.OPAQUE);
      p.gravity = Gravity.TOP | Gravity.START; wm.addView(v, p);
      H.postDelayed(() -> { applyMode(c); wm.removeView(v); }, 450);
    }, delay);
  }
}

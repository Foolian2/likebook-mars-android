package org.likebook.ink;
import android.content.*; import android.database.Cursor; import android.graphics.*; import android.media.AudioManager; import android.net.*; import android.net.wifi.WifiManager; import android.provider.*; import android.util.Log;
import java.io.*; import java.net.*; import java.util.*; import java.util.concurrent.*; import java.util.zip.*;
/** Sleep picture and Wi-Fi during sleep. The display driver draws /data/misc/standby.jpg when the screen goes off; without that file the page stays. */
final class Sleep {
  static final String PICTURE = "ink_sleep_picture", WIFI = "ink_wifi_sleep_off"; private static final String RESTORE = "ink_wifi_restore", TURN = "ink_sleep_turn", TAG = "InkSleep";
  static final int OWN = 0, RANDOM = 1, NONE = 2;
  static final String[] NAMES = {"My pictures, in turn (folder Pictures/Sleep)", "A new random photo from Unsplash each time", "None: the page stays visible"};
  static final File SHOWN = new File("/data/misc/standby.jpg");  // PNG inside: the driver looks at the content, not the name
  private static final int W = 1404, H = 1872, KEEP = 4, MAX = 40 << 20;
  private static final String SOURCE = "https://picsum.photos/" + W + "/" + H + "?grayscale"; // random Unsplash photo, no account needed
  private static final ExecutorService DRAW = Executors.newSingleThreadExecutor(), LOAD = Executors.newSingleThreadExecutor();
  static int get(Context c, String k, int d) { return Settings.System.getInt(c.getContentResolver(), k, d); }
  static void put(Context c, String k, int v) { Settings.System.putInt(c.getContentResolver(), k, v); }

  /** Wi-Fi goes off with the screen and comes back with it, but only if it was on. It stays on while sound is playing. */
  static void wifi(Context c, boolean on) {
    WifiManager w = c.getSystemService(WifiManager.class);
    if (on) { if (get(c, RESTORE, 0) == 1) { put(c, RESTORE, 0); w.setWifiEnabled(true); } }
    else if (get(c, WIFI, 1) == 1 && w.isWifiEnabled() && !c.getSystemService(AudioManager.class).isMusicActive()) { put(c, RESTORE, 1); w.setWifiEnabled(false); }
  }
  /** Prepares the picture for the next time the screen goes off. */
  static void next(Context c, Runnable done) {
    DRAW.execute(() -> {
      try {
        int m = get(c, PICTURE, OWN); File ready = m == RANDOM ? oldest(c) : null;
        if (m == NONE) SHOWN.delete();
        else if (ready != null) { save(SHOWN, read(new FileInputStream(ready))); ready.delete(); }
        else { byte[] b = own(c); if (b != null) save(SHOWN, render(b)); }
      } catch (Exception | OutOfMemoryError e) { Log.w(TAG, "sleep picture", e); }
      if (done != null) done.run();
    });
    load(c);
  }
  /** Keeps a few random photos ready, so one is there without a connection. My pictures fill in when there is none. */
  static void load(Context c) {
    LOAD.execute(() -> {
      try {
        ConnectivityManager n = c.getSystemService(ConnectivityManager.class);
        while (get(c, PICTURE, OWN) == RANDOM && pool(c).length < KEEP && n.getActiveNetwork() != null && !n.isActiveNetworkMetered()) {
          HttpURLConnection h = (HttpURLConnection) new URL(SOURCE).openConnection(); h.setConnectTimeout(15000); h.setReadTimeout(20000); h.setUseCaches(false);
          try { if (h.getResponseCode() != 200) throw new IOException("answer " + h.getResponseCode()); save(new File(dir(c), System.currentTimeMillis() + ".png"), render(read(h.getInputStream()))); } finally { h.disconnect(); }
        }
      } catch (Exception | OutOfMemoryError e) { Log.w(TAG, "random photo: " + e); }
    });
  }
  private static File dir(Context c) { File d = new File(c.createDeviceProtectedStorageContext().getFilesDir(), "sleep"); d.mkdirs(); return d; }
  private static File[] pool(Context c) { File[] f = dir(c).listFiles((d, n) -> n.endsWith(".png")); return f == null ? new File[0] : f; }
  private static File oldest(Context c) { File[] f = pool(c); Arrays.sort(f); return f.length == 0 ? null : f[0]; }
  private static byte[] own(Context c) throws IOException {
    List<Long> ids = new ArrayList<>(); Uri u = MediaStore.Images.Media.EXTERNAL_CONTENT_URI;
    try (Cursor q = c.getContentResolver().query(u, new String[]{"_id"}, "relative_path LIKE ?", new String[]{"Pictures/Sleep/%"}, "_display_name")) { while (q != null && q.moveToNext()) ids.add(q.getLong(0)); }
    if (ids.isEmpty()) return null; int t = get(c, TURN, 0) % ids.size(); put(c, TURN, t + 1); return read(c.getContentResolver().openInputStream(ContentUris.withAppendedId(u, ids.get(t))));
  }
  private static byte[] read(InputStream s) throws IOException {
    try (InputStream i = s) { ByteArrayOutputStream o = new ByteArrayOutputStream(); byte[] b = new byte[65536]; int n; while ((n = i.read(b)) > 0) { o.write(b, 0, n); if (o.size() > MAX) throw new IOException("too large"); } return o.toByteArray(); }
  }
  private static void save(File f, byte[] b) throws IOException { // in one step, so the driver never sees half a picture
    File t = new File(f.getPath() + ".new"); try (FileOutputStream o = new FileOutputStream(t)) { o.write(b); o.getFD().sync(); } t.setReadable(true, false); if (!t.renameTo(f)) throw new IOException("rename " + f);
  }
  /** Crops to the screen, stretches the contrast and dithers to the panel's 16 greys. */
  private static byte[] render(byte[] src) throws IOException {
    BitmapFactory.Options o = new BitmapFactory.Options(); o.inJustDecodeBounds = true; BitmapFactory.decodeByteArray(src, 0, src.length, o); if (o.outWidth <= 0) throw new IOException("not a picture");
    o.inJustDecodeBounds = false; o.inSampleSize = 1; while (o.outWidth / (o.inSampleSize * 2) >= W && o.outHeight / (o.inSampleSize * 2) >= H) o.inSampleSize *= 2;
    Bitmap b = BitmapFactory.decodeByteArray(src, 0, src.length, o), p = Bitmap.createBitmap(W, H, Bitmap.Config.ARGB_8888); if (b == null) throw new IOException("not a picture");
    float s = Math.max((float) W / b.getWidth(), (float) H / b.getHeight()); Matrix m = new Matrix(); m.setScale(s, s); m.postTranslate((W - b.getWidth() * s) / 2, (H - b.getHeight() * s) / 2);
    Canvas v = new Canvas(p); v.drawColor(Color.WHITE); v.drawBitmap(b, m, new Paint(Paint.FILTER_BITMAP_FLAG)); b.recycle();
    byte[] g = new byte[W * H]; int[] row = new int[W], hist = new int[256];
    for (int y = 0; y < H; y++) { p.getPixels(row, 0, W, 0, y, W, 1); for (int x = 0; x < W; x++) { int c = row[x], l = ((c >> 16 & 255) * 77 + (c >> 8 & 255) * 150 + (c & 255) * 29) >> 8; g[y * W + x] = (byte) l; hist[l]++; } }
    p.recycle(); int lo = 0, hi = 255, cut = W * H / 200; for (int n = 0; lo < 100 && (n += hist[lo]) < cut; ) lo++; for (int n = 0; hi > 155 && (n += hist[hi]) < cut; ) hi--;
    ByteArrayOutputStream z = new ByteArrayOutputStream(1 << 20); DeflaterOutputStream d = new DeflaterOutputStream(z, new Deflater(4)); int[] e = new int[W + 2], f = new int[W + 2]; byte[] line = new byte[W + 1];
    for (int y = 0; y < H; y++) { int right = 0; // Floyd-Steinberg, errors in sixteenths
      for (int x = 0; x < W; x++) { int want = ((g[y * W + x] & 255) - lo) * 255 / (hi - lo) + (right + e[x + 1]) / 16, q = Math.max(0, Math.min(15, (want + 8) / 17)), r = Math.max(-64, Math.min(64, want - q * 17)); line[x + 1] = (byte) (q * 17); right = r * 7; f[x] += r * 3; f[x + 1] += r * 5; f[x + 2] += r; }
      d.write(line); int[] t = e; e = f; f = t; Arrays.fill(f, 0); }
    d.close(); ByteArrayOutputStream out = new ByteArrayOutputStream(z.size() + 64); DataOutputStream w = new DataOutputStream(out); w.writeLong(0x89504E470D0A1A0AL);
    ByteArrayOutputStream hb = new ByteArrayOutputStream(); DataOutputStream hd = new DataOutputStream(hb); hd.writeInt(W); hd.writeInt(H); hd.write(new byte[]{8, 0, 0, 0, 0}); chunk(w, "IHDR", hb.toByteArray()); chunk(w, "IDAT", z.toByteArray()); chunk(w, "IEND", new byte[0]); return out.toByteArray();
  }
  private static void chunk(DataOutputStream w, String type, byte[] b) throws IOException { byte[] t = type.getBytes("US-ASCII"); CRC32 c = new CRC32(); c.update(t); c.update(b); w.writeInt(b.length); w.write(t); w.write(b); w.writeInt((int) c.getValue()); }
}

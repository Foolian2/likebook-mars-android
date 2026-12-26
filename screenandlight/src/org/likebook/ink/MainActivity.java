package org.likebook.ink;
import android.app.Activity; import android.graphics.BitmapFactory; import android.os.Bundle; import android.provider.Settings; import android.widget.*;
public class MainActivity extends Activity {
  private LinearLayout box;
  private interface Set { void to(int v); }
  private void text(String s, int size) { TextView t = new TextView(this); t.setText(s); t.setTextSize(size); t.setTextColor(0xff000000); t.setPadding(0, 32, 0, 12); box.addView(t); }
  private void slider(String name, int value, final Set set) {
    text(name, 18); SeekBar b = new SeekBar(this); b.setMax(255); b.setProgress(value); b.setPadding(40, 24, 40, 24); b.setContentDescription(name); box.addView(b);
    b.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() { public void onProgressChanged(SeekBar s, int v, boolean user) { if (user) set.to(v); } public void onStartTrackingTouch(SeekBar s) {} public void onStopTrackingTouch(SeekBar s) {} });
  }
  private void choice(String name, String[] names, int base, int cur, final Set set) {
    text(name, 18); RadioGroup g = new RadioGroup(this); box.addView(g);
    for (int i = 0; i < names.length; i++) { RadioButton r = new RadioButton(this); r.setId(base + i); r.setText(names[i]); r.setTextSize(17); r.setPadding(16, 18, 0, 18); g.addView(r); }
    g.check(base + cur); g.setOnCheckedChangeListener((x, id) -> set.to(id - base));
  }
  private ImageView preview;
  private void show() { BitmapFactory.Options o = new BitmapFactory.Options(); o.inSampleSize = 3; preview.setImageBitmap(BitmapFactory.decodeFile(Sleep.SHOWN.getPath(), o)); }
  private void another() { Sleep.next(getApplicationContext(), () -> runOnUiThread(this::show)); }
  @Override protected void onResume() {
    super.onResume(); box = new LinearLayout(this); box.setOrientation(LinearLayout.VERTICAL); box.setPadding(56, 24, 56, 24); box.setBackgroundColor(0xffffffff);
    slider("White light", Settings.System.getInt(getContentResolver(), Settings.System.SCREEN_BRIGHTNESS, 0), v -> { Settings.System.putInt(getContentResolver(), Settings.System.SCREEN_BRIGHTNESS_MODE, 0); Settings.System.putInt(getContentResolver(), Settings.System.SCREEN_BRIGHTNESS, v); });
    slider("Warm light", Ink.warm(this), v -> Ink.setWarm(this, v));
    choice("Refresh mode", Ink.NAMES, 1000, Ink.modeIndex(this), v -> Ink.setMode(this, v));
    Button b = new Button(this); b.setText("Refresh screen now"); b.setOnClickListener(x -> Ink.fullRefresh(getApplicationContext(), 100)); box.addView(b);
    choice("Sleep picture", Sleep.NAMES, 2000, Sleep.get(this, Sleep.PICTURE, Sleep.OWN), v -> { Sleep.put(this, Sleep.PICTURE, v); another(); });
    preview = new ImageView(this); preview.setAdjustViewBounds(true); preview.setContentDescription("Next sleep picture"); box.addView(preview, new LinearLayout.LayoutParams(468, 624));
    Button a = new Button(this); a.setText("Another picture"); a.setOnClickListener(x -> another()); box.addView(a); show();
    text("Wi-Fi", 18); Switch w = new Switch(this); w.setText("Turn Wi-Fi off while the screen is off. It comes back when you wake the reader. Downloads and LocalSend pause until then."); w.setTextSize(17); w.setPadding(0, 12, 0, 40);
    w.setChecked(Sleep.get(this, Sleep.WIFI, 1) == 1); w.setOnCheckedChangeListener((x, v) -> Sleep.put(this, Sleep.WIFI, v ? 1 : 0)); box.addView(w);
    ScrollView s = new ScrollView(this); s.addView(box); setContentView(s);
  }
}

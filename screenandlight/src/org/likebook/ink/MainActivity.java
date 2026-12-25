package org.likebook.ink;
import android.app.Activity; import android.os.Bundle; import android.provider.Settings; import android.widget.*;
public class MainActivity extends Activity {
  private LinearLayout box;
  private interface Set { void to(int v); }
  private void text(String s, int size) { TextView t = new TextView(this); t.setText(s); t.setTextSize(size); t.setTextColor(0xff000000); t.setPadding(0, 32, 0, 12); box.addView(t); }
  private void slider(String name, int value, final Set set) {
    text(name, 18); SeekBar b = new SeekBar(this); b.setMax(255); b.setProgress(value); b.setPadding(40, 24, 40, 24); b.setContentDescription(name); box.addView(b);
    b.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() { public void onProgressChanged(SeekBar s, int v, boolean user) { if (user) set.to(v); } public void onStartTrackingTouch(SeekBar s) {} public void onStopTrackingTouch(SeekBar s) {} });
  }
  @Override protected void onResume() {
    super.onResume(); box = new LinearLayout(this); box.setOrientation(LinearLayout.VERTICAL); box.setPadding(56, 24, 56, 24); box.setBackgroundColor(0xffffffff);
    slider("White light", Settings.System.getInt(getContentResolver(), Settings.System.SCREEN_BRIGHTNESS, 0), v -> { Settings.System.putInt(getContentResolver(), Settings.System.SCREEN_BRIGHTNESS_MODE, 0); Settings.System.putInt(getContentResolver(), Settings.System.SCREEN_BRIGHTNESS, v); });
    slider("Warm light", Ink.warm(this), v -> Ink.setWarm(this, v));
    text("Refresh mode", 18); RadioGroup g = new RadioGroup(this); box.addView(g); int cur = Ink.modeIndex(this);
    for (int i = 0; i < Ink.NAMES.length; i++) { RadioButton r = new RadioButton(this); r.setId(1000 + i); r.setText(Ink.NAMES[i]); r.setTextSize(17); r.setPadding(16, 18, 0, 18); g.addView(r); }
    g.check(1000 + cur); g.setOnCheckedChangeListener((x, id) -> Ink.setMode(this, id - 1000));
    Button b = new Button(this); b.setText("Refresh screen now"); b.setOnClickListener(x -> Ink.fullRefresh(getApplicationContext(), 100)); box.addView(b);
    ScrollView s = new ScrollView(this); s.addView(box); setContentView(s);
  }
}

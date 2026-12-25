package org.likebook.ink;
import android.service.quicksettings.*;
public class ModeTile extends TileService {
  private void show() { int i = Ink.modeIndex(this); Tile t = getQsTile(); t.setLabel(Ink.NAMES[i]); t.setState(i == 0 ? Tile.STATE_INACTIVE : Tile.STATE_ACTIVE); t.updateTile(); }
  @Override public void onStartListening() { show(); }
  @Override public void onClick() { Ink.setMode(this, (Ink.modeIndex(this) + 1) % Ink.MODES.length); show(); }
}

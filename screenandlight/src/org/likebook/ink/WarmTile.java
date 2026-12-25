package org.likebook.ink;
import android.content.Intent; import android.service.quicksettings.*;
public class WarmTile extends TileService {
  @Override public void onStartListening() { Tile t = getQsTile(); t.setState(Ink.warm(this) > 0 ? Tile.STATE_ACTIVE : Tile.STATE_INACTIVE); t.updateTile(); }
  @Override public void onClick() { startActivityAndCollapse(new Intent(this, MainActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); }
}

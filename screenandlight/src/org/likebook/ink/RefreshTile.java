package org.likebook.ink;
import android.content.Intent; import android.service.quicksettings.*;
public class RefreshTile extends TileService {
  @Override public void onStartListening() { Tile t = getQsTile(); t.setState(Tile.STATE_INACTIVE); t.updateTile(); }
  @Override public void onClick() { sendBroadcast(new Intent(Intent.ACTION_CLOSE_SYSTEM_DIALOGS)); Ink.fullRefresh(getApplicationContext(), 900); }
}

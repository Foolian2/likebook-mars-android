"""Make KOReader's RK3368 full refresh use InkControl's broadcast (Android 10 has no View.setByEinkUpdateMode). Usage: patch.py <apktool dir>"""
import re, sys, pathlib
p = pathlib.Path(sys.argv[1]) / 'smali/org/koreader/launcher/device/epd/rockchip/RK33xxEPDController$Companion.smali'
s = p.read_text(encoding='utf8')
new = '''.method public final requestEpdMode(Ljava/lang/String;)Z
    .locals 3

    :try_start_0
    invoke-static {}, Landroid/app/ActivityThread;->currentApplication()Landroid/app/Application;
    move-result-object v0
    new-instance v1, Landroid/content/Intent;
    const-string v2, "org.likebook.ink.FULL_REFRESH"
    invoke-direct {v1, v2}, Landroid/content/Intent;-><init>(Ljava/lang/String;)V
    const-string v2, "org.likebook.ink"
    invoke-virtual {v1, v2}, Landroid/content/Intent;->setPackage(Ljava/lang/String;)Landroid/content/Intent;
    const/high16 v2, 0x10000000
    invoke-virtual {v1, v2}, Landroid/content/Intent;->addFlags(I)Landroid/content/Intent;
    invoke-virtual {v0, v1}, Landroid/content/Context;->sendBroadcast(Landroid/content/Intent;)V
    :try_end_0
    .catch Ljava/lang/Exception; {:try_start_0 .. :try_end_0} :catch_0

    const/4 v0, 0x1
    return v0

    :catch_0
    const/4 v0, 0x0
    return v0
.end method'''
s, n = re.subn(r'\.method public final requestEpdMode\(Ljava/lang/String;\)Z.*?\.end method', lambda m: new, s, flags=re.S)
assert n == 1; p.write_text(s, encoding='utf8', newline='\n'); print('patched')

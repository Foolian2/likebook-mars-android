# Rockchip loader client for the Likebook Mars (T80D). Writes only the partitions listed in $map, never the bootloader or the
# screen calibration (wbf), and reads everything back. Called by flash.ps1.
param([ValidateSet('check','write','reset')][string]$Mode='check', [string]$PartList='', [string]$Dir=(Join-Path $PSScriptRoot '..\out'))
$Parts = @($PartList.Split(',') | Where-Object { $_ })
$map = @{ misc=@(0x8000,0x2000); resource=@(0xA000,0x8000); boot=@(0x22000,0x10000); system=@(0x18C000,0x400000); vendor=@(0x594000,0x100000); data=@(0x796400,0x2000) }  # data: only its first 4 MB, to blank it
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @'
using System; using System.IO; using System.Runtime.InteropServices; using Microsoft.Win32.SafeHandles;
public class RkRw : IDisposable {
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
  static extern SafeFileHandle CreateFile(string n, uint a, uint s, IntPtr p, uint c, uint f, IntPtr t);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool ReadFile(SafeFileHandle h, byte[] b, int n, out int r, IntPtr o);
  [DllImport("kernel32.dll", SetLastError=true)] static extern bool WriteFile(SafeFileHandle h, byte[] b, int n, out int w, IntPtr o);
  SafeFileHandle hin, hout; uint tag = 1;
  static SafeFileHandle Open(string p) {
    var h = CreateFile(p, 0xC0000000, 3, IntPtr.Zero, 3, 0, IntPtr.Zero);
    if (h.IsInvalid) throw new IOException("open " + p + " error " + Marshal.GetLastWin32Error()); return h; }
  public RkRw(string path) { hin = Open(path + "\\PIPE00"); hout = Open(path + "\\PIPE01"); }
  int Rd(byte[] b, int n) { int r; if (!ReadFile(hin, b, n, out r, IntPtr.Zero)) throw new IOException("read error " + Marshal.GetLastWin32Error()); return r; }
  public byte[] Cmd(byte op, uint lba, ushort sectors, int len) {
    if (op != 0x00 && op != 0x01 && op != 0x14 && op != 0x1A && op != 0x1B && op != 0xFF) throw new InvalidOperationException("only read commands are allowed");
    var c = new byte[31]; tag++;
    BitConverter.GetBytes(0x43425355u).CopyTo(c, 0); BitConverter.GetBytes(tag).CopyTo(c, 4); BitConverter.GetBytes((uint)len).CopyTo(c, 8);
    c[12] = 0x80; c[14] = (byte)(op == 0x14 ? 10 : 6); c[15] = op;
    if (op == 0x14) { c[17]=(byte)(lba>>24); c[18]=(byte)(lba>>16); c[19]=(byte)(lba>>8); c[20]=(byte)lba; c[22]=(byte)(sectors>>8); c[23]=(byte)sectors; }
    int w; if (!WriteFile(hout, c, 31, out w, IntPtr.Zero) || w != 31) throw new IOException("command error " + Marshal.GetLastWin32Error());
    var d = new byte[len]; int got = 0;
    while (got < len) { var t = new byte[len - got]; int r = Rd(t, t.Length); if (r == 0) throw new IOException("empty read"); Array.Copy(t, 0, d, got, r); got += r; if (op != 0x14) break; }
    var s = new byte[13]; if (Rd(s, 13) != 13) throw new IOException("short status");
    if (BitConverter.ToUInt32(s, 0) != 0x53425355u || BitConverter.ToUInt32(s, 4) != tag) throw new IOException("status mismatch");
    if (s[12] != 0) throw new IOException("device refused command " + op.ToString("x") + " at sector " + lba);
    return d; }
  public void Write(uint lba, byte[] d, int len) { uint e = lba + (uint)(len/512); bool ok=false;
    foreach (var r in Allowed) if (lba >= r[0] && e <= r[0]+r[1]) ok=true; if (!ok || len % 512 != 0) throw new InvalidOperationException("write outside allowed partitions");
    var c = new byte[31]; tag++; int n=len/512; BitConverter.GetBytes(0x43425355u).CopyTo(c,0); BitConverter.GetBytes(tag).CopyTo(c,4); BitConverter.GetBytes((uint)len).CopyTo(c,8);
    c[14]=10; c[15]=0x15; c[17]=(byte)(lba>>24); c[18]=(byte)(lba>>16); c[19]=(byte)(lba>>8); c[20]=(byte)lba; c[22]=(byte)(n>>8); c[23]=(byte)n;
    int w; if (!WriteFile(hout,c,31,out w,IntPtr.Zero)||w!=31) throw new IOException("command error"); if (!WriteFile(hout,d,len,out w,IntPtr.Zero)||w!=len) throw new IOException("data error "+Marshal.GetLastWin32Error());
    var s=new byte[13]; if (Rd(s,13)!=13||BitConverter.ToUInt32(s,0)!=0x53425355u||BitConverter.ToUInt32(s,4)!=tag||s[12]!=0) throw new IOException("write refused at "+lba); }
  public uint[][] Allowed = new uint[0][];
  public void Put(uint start, string file) { using (var f=File.OpenRead(file)) { uint l=start; var d=new byte[65536]; int r; while ((r=f.Read(d,0,d.Length))>0) { int n=(r+511)/512*512; for(int i=r;i<n;i++) d[i]=0; Write(l,d,n); l+=(uint)(n/512); } } }
  public bool Same(uint start, string file) { using (var f=File.OpenRead(file)) { uint l=start; var d=new byte[65536]; int r; while ((r=f.Read(d,0,d.Length))>0) { ushort n=(ushort)((r+511)/512); var g=Cmd(0x14,l,n,n*512); for(int i=0;i<r;i++) if(g[i]!=d[i]) { Console.WriteLine("mismatch at sector "+(l+i/512)); return false; } l+=n; } } return true; }
  public string Dump(uint start, uint count, string file) {
    using (var sha = System.Security.Cryptography.SHA256.Create()) using (var f = new FileStream(file, FileMode.CreateNew)) {
      uint done = 0; while (done < count) { ushort n = (ushort)Math.Min(128u, count - done); var d = Cmd(0x14, start + done, n, n * 512);
        f.Write(d, 0, d.Length); sha.TransformBlock(d, 0, d.Length, d, 0); done += n; }
      sha.TransformFinalBlock(new byte[0], 0, 0); return BitConverter.ToString(sha.Hash).Replace("-", "").ToLower(); } }
  public void Dispose() { hin.Dispose(); hout.Dispose(); }
}
'@
$dev = Get-PnpDevice -PresentOnly | Where-Object InstanceId -like 'USB\VID_2207&PID_330A*' | Select-Object -First 1
if (-not $dev) { throw 'No Rockchip loader device (2207:330A) found' }
"device: $($dev.InstanceId) status: $($dev.Status) $($dev.FriendlyName)"
$key = '##?#' + $dev.InstanceId.Replace('\','#')
$paths = Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceClasses' | ForEach-Object {
  $g = $_.PSChildName; if (Test-Path -LiteralPath "$($_.PSPath)\$key#$g") { '\\?\' + $dev.InstanceId.Replace('\','#') + '#' + $g } }
$rk = $null; foreach ($p in $paths) { try { $rk = New-Object RkRw $p; "path: $p"; break } catch { "skip ${p}: $($_.Exception.InnerException.Message)" } }
if (-not $rk) { throw 'Could not open the loader interface' }
try {
  if ($Mode -eq 'reset') { [void]$rk.Cmd(0xFF,0,0,0); 'reset sent'; return }
  $asc=[Text.Encoding]::ASCII; $off=$null
  foreach ($o in 0,0x2000) { $r=$asc.GetString($rk.Cmd(0x14,[uint32](0xA000-$o),1,512),0,4); $b=$asc.GetString($rk.Cmd(0x14,[uint32](0x22000-$o),1,512),0,8); $e=$rk.Cmd(0x14,[uint32](0x18C002-$o),1,512); $v=$rk.Cmd(0x14,[uint32](0x594002-$o),1,512)
    "offset ${o}: resource='$r' boot='$b' system=$($e[56].ToString('x'))$($e[57].ToString('x')) vendor=$($v[56].ToString('x'))$($v[57].ToString('x'))"
    if ($r -eq 'RSCE' -and $b -eq 'ANDROID!' -and $e[56] -eq 0x53 -and $e[57] -eq 0xEF -and $v[56] -eq 0x53 -and $v[57] -eq 0xEF) { $off=$o } }
  if ($null -eq $off) { throw 'Partition layout not recognised; nothing written' }; "using offset $off"
  $rk.Allowed = [uint32[][]]@($map.Values | ForEach-Object { ,[uint32[]]@(($_[0]-$off),$_[1]) })
  if ($Mode -eq 'check') { 'Layout recognised. Nothing was written.' }
  else { foreach ($p in $Parts) { $f="$Dir\$p.img"; $m=$map[$p]; if (-not $m -or (Get-Item $f).Length -gt $m[1]*512) { throw "bad partition or size: $p" } }
    foreach ($p in $Parts) { $f="$Dir\$p.img"; $l=[uint32]($map[$p][0]-$off); $t=[Diagnostics.Stopwatch]::StartNew(); $rk.Put($l,$f); $w=[int]$t.Elapsed.TotalSeconds; $k=$rk.Same($l,$f); "$(Get-Date -Format HH:mm:ss) $p written ${w}s, read-back match: $k"; if (-not $k) { throw "verification failed: $p" } } }
} finally { $rk.Dispose() }

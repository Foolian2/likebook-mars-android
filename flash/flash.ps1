# Flashes the built images and checks them by reading back. Windows, with the Rockchip USB driver installed.
#   .\flash.ps1 -Wipe                 first install: writes everything and ERASES ALL DATA on the reader
#   .\flash.ps1 -Parts vendor         update one or more parts (system,vendor,resource,boot), keeps your data
#   .\flash.ps1 -Dir ..\out\android14 -Wipe     the same for the Android 14 images
param([string]$Parts='system,vendor,resource,boot', [string]$Dir=(Join-Path $PSScriptRoot '..\out'), [string]$Adb='adb', [switch]$Wipe)
$ErrorActionPreference='Continue'; $w=Join-Path $PSScriptRoot 'rkloader.ps1'; function Say($m){ "$(Get-Date -Format HH:mm:ss) $m" }
function Loader { Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -match 'VID_2207&PID_330A' -and $_.Status -eq 'OK' } }
$Dir=(Resolve-Path $Dir).Path; $list=@($Parts.Split(',')); if ($Wipe) { $list+=$(if (Test-Path (Join-Path $Dir 'data.img')) { 'data' } else { 'misc' }); if ((Read-Host 'This erases ALL data on the reader. Type ERASE to continue') -cne 'ERASE') { exit 1 } }
foreach ($l in Get-Content (Join-Path $Dir 'SHA256SUMS')) { $h,$n=$l -split '\s+\*?'; if ($list -contains $n.Replace('.img','') -and (Get-FileHash (Join-Path $Dir $n)).Hash -ne $h) { Say "$n is damaged, stopping"; exit 1 } }
if (-not (Loader)) { if ((& $Adb devices) -match '\tdevice') { Say 'Restarting into loader mode'; & $Adb reboot loader } else { Say 'Waiting for loader mode: with the cable in the PC, hold a pin in the hole next to the USB port while restarting with the power button' } }
$end=(Get-Date).AddMinutes(15); while (-not (Loader)) { if ((Get-Date) -gt $end) { Say 'No reader found'; exit 1 }; Start-Sleep 1 }; Start-Sleep 4
Say "Writing $($list -join ', ') - keep the cable in and do not touch the reader"
$o=powershell.exe -NoProfile -ExecutionPolicy Bypass -File $w -Mode write -PartList ($list -join ',') -Dir $Dir 2>&1 | Out-String; $o
if (([regex]::Matches($o,'read-back match: True')).Count -ne $list.Count) { Say 'FAILED: not everything was verified. The reader stays in loader mode; run this again.'; exit 1 }
$null=powershell.exe -NoProfile -ExecutionPolicy Bypass -File $w -Mode reset 2>&1; Say 'All parts verified. The reader is restarting.'

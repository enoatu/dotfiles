# Windows の更新を調べる、当てる、35日止める
# 調べると当てるは SYSTEM で動かす。遠隔からだと Windows に拒否されるため、windows_update.sh がタスクとして動かす
# 使い方 windows_update.ps1 <search か install か pause>
param([Parameter(Mandatory)][ValidateSet('search', 'install', 'pause')][string]$Mode)
$ErrorActionPreference = 'Stop'

$settings_key = 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings'

function Suspend-Update {
  $start_time = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
  $end_time = (Get-Date).AddDays(35).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
  foreach ($kind in 'Updates', 'FeatureUpdates', 'QualityUpdates') {
    Set-ItemProperty $settings_key "Pause${kind}StartTime" $start_time
    Set-ItemProperty $settings_key "Pause${kind}EndTime" $end_time
  }
  Set-ItemProperty $settings_key PauseUpdatesExpiryTime $end_time
  "$end_time まで更新を止めた"
}

if ($Mode -eq 'pause') {
  Suspend-Update
  exit
}

# 止めている間は見つからない更新があるおそれがあるので、いったん外し、終わったら必ず止め直す
Remove-ItemProperty $settings_key Pause*Time
try {
  $session = New-Object -ComObject Microsoft.Update.Session
  $updates = $session.CreateUpdateSearcher().Search('IsInstalled=0 and IsHidden=0').Updates
  "見つかった更新 $($updates.Count) 件"
  foreach ($update in $updates) { "$($update.Title) ($([math]::Round($update.MaxDownloadSize / 1MB)) MB)" }
  if ($Mode -eq 'search' -or $updates.Count -eq 0) { return }

  foreach ($update in $updates) { if (-not $update.EulaAccepted) { $update.AcceptEula() } }
  $downloader = $session.CreateUpdateDownloader()
  $downloader.Updates = $updates
  "ダウンロードの結果 $($downloader.Download().ResultCode) (2 は成功)"
  $installer = $session.CreateUpdateInstaller()
  $installer.Updates = $updates
  $install_result = $installer.Install()
  for ($index = 0; $index -lt $updates.Count; $index++) {
    $update_result = $install_result.GetUpdateResult($index)
    "$($updates.Item($index).Title) の結果 $($update_result.ResultCode) (2 は成功) 0x$('{0:X8}' -f $update_result.HResult)"
  }
  "再起動が要るか $($install_result.RebootRequired)"
} finally {
  Suspend-Update
}

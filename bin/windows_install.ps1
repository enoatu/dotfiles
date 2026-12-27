# Windows を、WSL の Debian が常に動くサーバーにするために、入れた物と変えた設定をまとめる
# 管理者の PowerShell 7 で動かす
# 使い方 windows_install.ps1 <公開鍵のファイル>
param([Parameter(Mandatory)][string]$PublicKeyFile)
$ErrorActionPreference = 'Stop'

# OpenSSH を入れ、Tailscale の端末からだけ、鍵だけで入れるようにする
Add-WindowsCapability -Online -Name OpenSSH.Server~~~~0.0.1.0
Get-NetFirewallRule -DisplayName '*OpenSSH*' -Direction Inbound | Set-NetFirewallRule -RemoteAddress 100.64.0.0/10
New-NetFirewallRule -Name ssh-from-tailscale -DisplayName 'SSH from Tailscale' -Direction Inbound -Protocol TCP -LocalPort 22 -Action Allow -Profile Any -RemoteAddress 100.64.0.0/10
Set-Service sshd -StartupType Automatic
Start-Service sshd
Start-Sleep 3
$key_file = "$env:ProgramData\ssh\administrators_authorized_keys"
Copy-Item $PublicKeyFile $key_file
icacls $key_file /inheritance:r /grant '*S-1-5-32-544:F' /grant '*S-1-5-18:F'
$config_file = "$env:ProgramData\ssh\sshd_config"
@('PasswordAuthentication no') + (Get-Content $config_file) | Set-Content $config_file -Encoding ascii
Restart-Service sshd

# ログインする前も Tailscale をつなぐ
& "$env:ProgramFiles\Tailscale\tailscale.exe" set --unattended=true

# 電源につないでいる間は、スリープと休止をしない
powercfg /change standby-timeout-ac 0
powercfg /change hibernate-timeout-ac 0

# 更新を35日止める。期限が切れる前に、更新を当ててから止め直す
$settings_key = 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings'
$start_time = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
$end_time = (Get-Date).AddDays(35).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
foreach ($kind in 'Updates', 'FeatureUpdates', 'QualityUpdates') {
  Set-ItemProperty $settings_key "Pause${kind}StartTime" $start_time
  Set-ItemProperty $settings_key "Pause${kind}EndTime" $end_time
}
Set-ItemProperty $settings_key PauseUpdatesExpiryTime $end_time

# 更新で勝手に再起動しない
$policy_key = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'
New-Item $policy_key -Force
Set-ItemProperty $policy_key NoAutoRebootWithLoggedOnUsers 1 -Type DWord
Set-ItemProperty $policy_key AUOptions 2 -Type DWord

# WSL の Debian を入れ、何もつながっていなくても止まらないようにする
wsl --install -d Debian --no-launch
wsl --set-default Debian
"[general]`r`ninstanceIdleTimeout=-1" | Set-Content "$env:USERPROFILE\.wslconfig" -Encoding ascii

# ログインしたときに Debian を起動する
$user = "$env:COMPUTERNAME\$env:USERNAME"
$action = New-ScheduledTaskAction -Execute wsl.exe -Argument '-d Debian --exec /bin/true'
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -RestartCount 5 -RestartInterval (New-TimeSpan -Minutes 1)
Register-ScheduledTask -TaskName 'Start Debian' -Action $action -Trigger $trigger -Principal $principal -Settings $settings

# GPU を使う Godot と Blender を入れる。Blender は winget だと管理者の権限が要るので、公式の zip を使う
winget install --id GodotEngine.GodotEngine --version 4.8 --scope user --accept-source-agreements --accept-package-agreements --disable-interactivity
$blender_zip = "$env:TEMP\blender.zip"
curl.exe -fsSL https://download.blender.org/release/Blender5.0/blender-5.0.1-windows-x64.zip -o $blender_zip
if ((Get-FileHash $blender_zip).Hash -ne '921d77f6c505a35b2c2f6e67d4ad1c10b72418338ba0e0d3ea7f582a5e5fe46e') { throw 'Blender の zip の中身が公式と違う' }
Expand-Archive $blender_zip "$env:LOCALAPPDATA\Programs" -Force
Remove-Item $blender_zip

# 自動ログインの道具。画面で開き、パスワードを入れて Enable を押す
Invoke-WebRequest https://live.sysinternals.com/Autologon64.exe -OutFile "$env:PUBLIC\Desktop\Autologon64.exe"

# BIOS は手で変える。ASRock は Advanced の Onboard Devices Configuration にある Restore on AC/Power Loss を Always On にする

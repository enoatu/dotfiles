#!/usr/bin/env bash
# Debian から、Windows の更新を調べる、当てる、35日止める、再起動する
# 使い方 windows_update.sh <search か install か log か pause か reboot>
#   search と install は裏で動くので、log で結果を見る。最後に「終わった」と出れば終わり

set -euo pipefail

mode=${1:?使い方 windows_update.sh <search か install か log か pause か reboot>}
script_dir=$(cd "$(dirname "$0")" && pwd)
windows_host=${WINDOWS_HOST:?Windows の SSH の接続先を WINDOWS_HOST に入れる}
windows_dir='C:\ProgramData\dotfiles'

run_powershell() {
  local encoded_command
  encoded_command=$(printf '%s\n' "\$ErrorActionPreference = 'Stop'; \$ProgressPreference = 'SilentlyContinue'; [Console]::OutputEncoding = [Text.Encoding]::UTF8" "$1" | iconv -t UTF-16LE | base64 -w0)
  ssh -o BatchMode=yes -o ConnectTimeout=10 "$windows_host" "powershell -NoProfile -EncodedCommand $encoded_command" < /dev/null | tr -d '\r'
}

copy_script() {
  run_powershell "New-Item '$windows_dir' -ItemType Directory -Force | Out-Null"
  scp -q -o BatchMode=yes -o ConnectTimeout=10 "$script_dir/windows_update.ps1" "$windows_host:C:/ProgramData/dotfiles/windows_update.ps1"
}

case "$mode" in
  search|install)
    copy_script
    run_powershell "if ((Get-ScheduledTask 'Update Windows' -ErrorAction SilentlyContinue).State -eq 'Running') { throw '前の更新の処理がまだ動いている' }
\$command = \"& '$windows_dir\\windows_update.ps1' $mode *>&1 | Out-File '$windows_dir\\update.log' -Encoding utf8; '終わった' | Out-File '$windows_dir\\update.log' -Encoding utf8 -Append\"
\$action = New-ScheduledTaskAction -Execute powershell.exe -Argument \"-NoProfile -ExecutionPolicy Bypass -Command \`\"\$command\`\"\"
\$principal = New-ScheduledTaskPrincipal -UserId SYSTEM -RunLevel Highest
\$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 6)
Remove-Item '$windows_dir\\update.log' -ErrorAction SilentlyContinue
Register-ScheduledTask -TaskName 'Update Windows' -Action \$action -Principal \$principal -Settings \$settings -Force | Out-Null
Start-ScheduledTask 'Update Windows'
'$mode を始めた。結果は log で見る'"
    ;;
  log)
    run_powershell "Get-Content '$windows_dir\\update.log' -Encoding utf8"
    ;;
  pause)
    copy_script
    run_powershell "powershell -NoProfile -ExecutionPolicy Bypass -File '$windows_dir\\windows_update.ps1' pause"
    ;;
  reboot)
    ssh -o BatchMode=yes -o ConnectTimeout=10 "$windows_host" 'shutdown /r /t 60' < /dev/null
    ;;
  *)
    echo "使い方 windows_update.sh <search か install か log か pause か reboot>" >&2
    exit 1
    ;;
esac

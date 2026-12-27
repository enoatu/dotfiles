#!/bin/bash
# WSL の Debian に、root で入れた物と変えた設定をまとめる
# 先に Windows で bin/windows_install.ps1 を動かす
# 使い方 windows_debian_install.sh <ユーザー名> <公開鍵のファイル> <Tailscale での名前>
# 終わったら、作ったユーザーで install.sh を動かす
set -eu

DEBIAN_USER=$1
PUBLIC_KEY_FILE=$2
TAILSCALE_HOSTNAME=$3
export DEBIAN_FRONTEND=noninteractive
. /etc/os-release

# 基本のツール
apt-get update
apt-get -y upgrade
apt-get -y install ca-certificates curl git zsh rsync openssh-server sudo locales build-essential unzip jq cron xvfb lsof

# Docker の公式の apt
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian $VERSION_CODENAME stable" > /etc/apt/sources.list.d/docker.list

# Tailscale の公式の apt
curl -fsSL "https://pkgs.tailscale.com/stable/debian/$VERSION_CODENAME.noarmor.gpg" -o /usr/share/keyrings/tailscale-archive-keyring.gpg
curl -fsSL "https://pkgs.tailscale.com/stable/debian/$VERSION_CODENAME.tailscale-keyring.list" -o /etc/apt/sources.list.d/tailscale.list

apt-get update
apt-get -y install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin tailscale

# 日本語と日本時間
sed -i 's/^# *\(ja_JP.UTF-8 UTF-8\)/\1/; s/^# *\(en_US.UTF-8 UTF-8\)/\1/' /etc/locale.gen
locale-gen
update-locale LANG=ja_JP.UTF-8
ln -sf /usr/share/zoneinfo/Asia/Tokyo /etc/localtime

# ユーザー
useradd -m -s /usr/bin/zsh "$DEBIAN_USER"
usermod -aG sudo,docker,adm "$DEBIAN_USER"

# 鍵だけで入れる SSH
install -d -m 700 -o "$DEBIAN_USER" -g "$DEBIAN_USER" "/home/$DEBIAN_USER/.ssh"
install -m 600 -o "$DEBIAN_USER" -g "$DEBIAN_USER" "$PUBLIC_KEY_FILE" "/home/$DEBIAN_USER/.ssh/authorized_keys"
printf 'PasswordAuthentication no\nPermitRootLogin no\n' > /etc/ssh/sshd_config.d/10-key-only.conf

# WSL の起動のときに systemd を使い、作ったユーザーで入る
printf '[boot]\nsystemd=true\n\n[user]\ndefault=%s\n' "$DEBIAN_USER" > /etc/wsl.conf

systemctl enable --now ssh docker tailscaled
systemctl restart ssh

# 表示された URL を開いて許可する
tailscale up --hostname="$TAILSCALE_HOSTNAME"

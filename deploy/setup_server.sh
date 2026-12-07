#!/bin/bash
# One-time setup of a fresh Ubuntu 24.04 server (DigitalOcean droplet) for Chip Trip.
# Run on the server as root:   bash setup_server.sh play.yourdomain.com
# Afterwards, upload the game from the Mac with deploy/upload.sh.
#
# What it sets up:
#   - Godot 4.7.2 (headless) runs the game server on port 7777, only reachable
#     from inside the server, restarted automatically if it ever stops
#   - Caddy serves the browser version at https://<domain> and passes
#     wss://<domain>/ws through to the game server; it gets and renews the
#     HTTPS certificate by itself
#   - a firewall that only lets in SSH, HTTP and HTTPS
#   - player accounts live in /var/lib/chiptrip/accounts.json
set -euo pipefail
DOMAIN="${1:?Usage: bash setup_server.sh play.yourdomain.com}"
GODOT_VER="4.7.2-stable"

# 2 GB of swap: the smallest droplets have 1 GB of memory, and importing the
# game's assets the first time needs more than that
if ! swapon --show | grep -q /swapfile; then
	fallocate -l 2G /swapfile
	chmod 600 /swapfile
	mkswap /swapfile
	swapon /swapfile
	echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y caddy unzip rsync ufw curl fontconfig libfontconfig1

# Godot, the same version the game is made with
if [ ! -x /usr/local/bin/godot ]; then
	cd /tmp
	curl -fL -o godot.zip "https://github.com/godotengine/godot/releases/download/${GODOT_VER}/Godot_v${GODOT_VER}_linux.x86_64.zip"
	unzip -o godot.zip
	install -m 755 "Godot_v${GODOT_VER}_linux.x86_64" /usr/local/bin/godot
	rm -f godot.zip "Godot_v${GODOT_VER}_linux.x86_64"
fi

# a user with no login that runs the game, and its folders
id chiptrip >/dev/null 2>&1 || useradd --system --create-home --home-dir /opt/chiptrip --shell /usr/sbin/nologin chiptrip
mkdir -p /opt/chiptrip/game /var/lib/chiptrip /var/www/chiptrip
chown -R chiptrip: /opt/chiptrip /var/lib/chiptrip
if [ ! -f /var/www/chiptrip/index.html ]; then
	echo '<!doctype html><title>Chip Trip</title><h1>Chip Trip is almost here.</h1>' > /var/www/chiptrip/index.html
fi

cat > /etc/systemd/system/chiptrip.service <<UNIT
[Unit]
Description=Chip Trip game server
After=network.target

[Service]
User=chiptrip
WorkingDirectory=/opt/chiptrip/game
ExecStart=/usr/local/bin/godot --headless --path /opt/chiptrip/game -- --server --port=7777 --data=/var/lib/chiptrip/accounts.json
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable chiptrip

cat > /etc/caddy/Caddyfile <<CADDY
${DOMAIN} {
	encode zstd gzip
	handle /ws {
		reverse_proxy 127.0.0.1:7777
	}
	handle {
		root * /var/www/chiptrip
		header Cross-Origin-Opener-Policy same-origin
		header Cross-Origin-Embedder-Policy require-corp
		# always check for a newer build (unchanged files are a quick 304)
		header Cache-Control "no-cache"
		file_server
	}
}
CADDY
systemctl restart caddy

ufw allow OpenSSH
ufw allow 80/tcp
ufw allow 443/tcp
ufw --force enable

echo ""
echo "Server ready. Now run deploy/upload.sh on the Mac to send the game over."

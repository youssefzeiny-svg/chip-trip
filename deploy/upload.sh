#!/bin/bash
# Send the game to the server and restart it. Run on the Mac from anywhere:
#   bash deploy/upload.sh root@SERVER_IP
# Sends the project (for the game server) and, if it has been exported,
# the browser version in build/web (for the website).
set -euo pipefail
SERVER="${1:?Usage: bash deploy/upload.sh root@SERVER_IP}"
cd "$(dirname "$0")/.."

echo "Sending the game server files ..."
rsync -az --delete \
	--exclude '.godot/' --exclude 'build/' --exclude 'export/' --exclude 'deploy/' \
	--exclude '*.command' --exclude '*.bat' --exclude '.DS_Store' --exclude 'CLAUDE.md' --exclude '.git/' \
	./ "$SERVER:/opt/chiptrip/game/"

if [ -f build/web/index.html ]; then
	echo "Sending the browser version ..."
	rsync -az --delete build/web/ "$SERVER:/var/www/chiptrip/"
else
	echo "(No browser build in build/web yet: only the game server is updated.)"
fi

echo "Preparing and restarting the game server (the first time takes a few minutes) ..."
ssh "$SERVER" 'chown -R chiptrip: /opt/chiptrip /var/www/chiptrip \
	&& systemctl stop chiptrip \
	&& sudo -u chiptrip /usr/local/bin/godot --headless --path /opt/chiptrip/game --editor --quit >/dev/null 2>&1; \
	systemctl start chiptrip && sleep 3 && systemctl is-active chiptrip'
echo "Done."

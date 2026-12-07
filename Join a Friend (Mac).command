#!/bin/bash
# Double-click to join a Chip Trip game hosted on another computer on the same Wi-Fi.
# The host double-clicks "Chip Trip - Play" on their Mac and tells you their address.
cd "$(dirname "$0")"

# find Godot: the usual places first, then anywhere Spotlight knows about
GODOT=""
for app in "/Applications/Godot.app" "$HOME/Applications/Godot.app" "$HOME/Downloads/Godot.app" "$HOME/Desktop/Godot.app"; do
	if [ -x "$app/Contents/MacOS/Godot" ]; then GODOT="$app/Contents/MacOS/Godot"; break; fi
done
if [ -z "$GODOT" ]; then
	app="$(mdfind "kMDItemFSName == 'Godot*.app'" | head -n 1)"
	if [ -n "$app" ] && [ -x "$app/Contents/MacOS/Godot" ]; then GODOT="$app/Contents/MacOS/Godot"; fi
fi
if [ -z "$GODOT" ]; then
	echo "Could not find Godot. Put Godot.app in Applications or Downloads and try again."
	read -r -p "Press Return to close."
	exit 1
fi

# the first time, Godot has to prepare the game's pictures and sounds
if [ ! -d ".godot/imported" ]; then
	echo "First time only: preparing the game. This takes a minute or two ..."
	"$GODOT" --headless --path "$PWD" --editor --quit >/dev/null 2>&1
fi

echo ""
read -r -p "Type the host's address (for example 192.168.1.160) and press Return: " ADDR
ADDR="$(echo "$ADDR" | tr -d '[:space:]')"
if [ -z "$ADDR" ]; then
	echo "No address typed."
	read -r -p "Press Return to close."
	exit 1
fi
echo "Opening Chip Trip, connecting to $ADDR ..."
nohup "$GODOT" --path "$PWD" -- --online --address="$ADDR" >/dev/null 2>&1 &
sleep 1
echo "Done. You can close this window; the game keeps running."

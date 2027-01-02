#!/bin/sh
# Installs borrd for this user, or removes it with --remove. Your data, in
# ~/.local/share/io.github.danielwu05.borrd, is never touched.
set -eu
id=io.github.danielwu05.borrd
here=$(cd "$(dirname "$0")" && pwd)
app="$HOME/.local/opt/borrd"
menu="$HOME/.local/share/applications/$id.desktop"
autostart="${XDG_CONFIG_HOME:-$HOME/.config}/autostart/$id.desktop"
icon="$HOME/.local/share/icons/hicolor/256x256/apps/$id.png"

if [ "${1:-}" = --remove ]; then
  rm -rf "$app"
  rm -f "$menu" "$icon" "$autostart"
  echo "borrd is removed. Your data is still there."
  exit
fi

mkdir -p "$(dirname "$app")" "$(dirname "$menu")" "$(dirname "$icon")"
# Copied first, so that a full disk leaves the version that is there.
rm -rf "$app.new"
cp -r "$here/app" "$app.new" || { rm -rf "$app.new"; exit 1; }
rm -rf "$app"
mv "$app.new" "$app"
cp "$here/borrd.png" "$icon"
cat > "$menu" <<END
[Desktop Entry]
Type=Application
Name=borrd
Comment=Planner and study app
Exec="$app/borrd"
Icon=$id
Categories=Office;Education;
StartupWMClass=$id
END
echo "borrd is installed. Look for it in your app menu."

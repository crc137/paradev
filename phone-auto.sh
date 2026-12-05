#!/usr/bin/env bash
BIN="$HOME/.local/bin/phone-auto" AUTO="$HOME/.config/autostart/phone-auto.desktop"
mkdir -p "${BIN%/*}" "${AUTO%/*}"
pkill -f "$BIN"; pkill -f 'scrcpy -s 6a13e44a'
cat > "$BIN" <<'RUN'
#!/usr/bin/env bash
ID=6a13e44a ADB="$HOME/Android/Sdk/platform-tools/adb"
export ADB XDG_RUNTIME_DIR="/run/user/$(id -u)"
exec 9>"$XDG_RUNTIME_DIR/phone-auto.lock"; flock -n 9 || exit 0
"$ADB" start-server 9>&-
while true; do
  "$ADB" -s "$ID" wait-for-usb-device 9>&- && scrcpy -s "$ID" --no-video --no-control --no-window 9>&- && "$ADB" -s "$ID" wait-for-usb-disconnect 9>&-
  sleep 2
done
RUN
chmod +x "$BIN"
printf '[Desktop Entry]\nType=Application\nName=Phone Auto\nExec=%s\nTerminal=false\n' "$BIN" > "$AUTO"
nohup "$BIN" >"$HOME/.cache/phone-auto.log" 2>&1 &
echo "Готово. Лог: ~/.cache/phone-auto.log"

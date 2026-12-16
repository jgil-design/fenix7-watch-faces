#!/bin/bash
# Builds all three faces into ./bin with the newest Connect IQ SDK installed
# by the SDK Manager. Signing key: $WATCHFACE_KEY, or ~/Downloads/watchface-key.der.
# A new key is generated there if none exists (keep it out of git).
set -e
cd "$(dirname "$0")"
SDK="$(ls -d ~/Library/Application\ Support/Garmin/ConnectIQ/Sdks/*/ | sort | tail -1)"
KEY="${WATCHFACE_KEY:-$HOME/Downloads/watchface-key.der}"
DEVICE="${DEVICE:-fenix7}"
echo "Using SDK: $SDK"
if [ ! -f "$KEY" ]; then
  echo "No signing key found, creating $KEY"
  openssl genrsa -out /tmp/watchface-key.pem 4096 2>/dev/null
  openssl pkcs8 -topk8 -inform PEM -outform DER -in /tmp/watchface-key.pem -out "$KEY" -nocrypt
  rm -f /tmp/watchface-key.pem
fi
mkdir -p bin
for APP in Daily Field Sonar; do
  DIR=$(echo "$APP" | tr '[:upper:]' '[:lower:]')
  echo "--- Building $APP ---"
  "$SDK/bin/monkeyc" -d "$DEVICE" -f "$DIR/monkey.jungle" -o "bin/$APP.prg" -y "$KEY" -w
done
echo "Done: bin/Daily.prg, bin/Field.prg, bin/Sonar.prg"

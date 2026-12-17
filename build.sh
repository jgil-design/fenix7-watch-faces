#!/bin/bash
# Builds all three faces into ./bin with the newest Connect IQ SDK installed
# by the SDK Manager.
# Signing key, first one found: $WATCHFACE_KEY, ../keys/watchface-key.der (a keys
# folder next to this project), ~/Downloads/watchface-key.der. If none exists, a
# new one is created in ../keys. Keep it out of git and keep using the same one.
set -e
cd "$(dirname "$0")"
SDK="$(ls -d ~/Library/Application\ Support/Garmin/ConnectIQ/Sdks/*/ | sort | tail -1)"
KEYS_DIR="$(cd .. && pwd)/keys"
if [ -n "$WATCHFACE_KEY" ]; then KEY="$WATCHFACE_KEY"
elif [ -f "$KEYS_DIR/watchface-key.der" ]; then KEY="$KEYS_DIR/watchface-key.der"
elif [ -f "$HOME/Downloads/watchface-key.der" ]; then KEY="$HOME/Downloads/watchface-key.der"
else KEY="$KEYS_DIR/watchface-key.der"; mkdir -p "$KEYS_DIR"
fi
echo "Using key: $KEY"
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

# Installing these watch faces with an AI agent

This file is for AI coding agents (Claude Code, Codex, Cursor and similar) helping someone build and install these faces. Humans can follow it too.

## Before you start

- **Supported watch:** Garmin fēnix 7, 47mm (260×260 screen, product id `fenix7`). Other models need layout changes because every position is in pixels for this screen. Don't just swap the device id and call it done.
- **Platform:** these steps are written for macOS. Linux and Windows work with the same SDK, with different paths and a different file-transfer tool.
- **What the person must do themselves:** sign in to their Garmin account, accept Garmin's SDK license agreement, approve software installs, and plug in the watch. Don't enter passwords or accept agreements on their behalf.

## Steps

1. **Install Java** (any current JDK, for example Temurin 21). Check with `java -version`.
2. **Install the Connect IQ SDK Manager** from Garmin's developer site (developer.garmin.com/connect-iq/sdk). The person signs in to their Garmin account in it.
3. In the SDK Manager, **download the latest SDK** and, under Devices, **the fēnix 7 device files**.
4. **Build:** from the repo root, run `./build.sh`. It finds the newest SDK, uses the signing key in a `keys` folder next to the repo (`../keys/watchface-key.der`), creating one there if there isn't one (override with `WATCHFACE_KEY=/path/to/key.der`), and writes `bin/Daily.prg`, `bin/Field.prg` and `bin/Sonar.prg`. Read the output: anything other than `BUILD SUCCESSFUL` for each face is a failure to fix. Warnings that say "Cannot determine if container access is using container type" are harmless.
5. **Copy to the watch:** connect it by USB. On a Mac, use OpenMTP (openmtp.ganeshrvel.com, in "Kalam mode") and copy the `.prg` files into `GARMIN/Apps`. If the watch doesn't show up, check macOS's accessory permission prompt and try another cable or port.
6. **Pick the face** on the watch: hold the middle-left button, then Watch Face. The watch may remove the `.prg` files from `GARMIN/Apps` after installing them. That's normal.

## Rules

- **Never commit the signing key** (`*.der`, `*.pem`). It's the developer's private signature. Keep using the same key between builds; the Connect IQ Store requires updates to be signed with the original key.
- **Don't upload or redistribute the Connect IQ SDK.** Garmin's license forbids it, so build on the person's own machine.
- **Fonts are generated.** If you change font sizes or the clock weight, run `python3 tools/gen_fonts.py` (needs Pillow) rather than editing `shared/resources/fonts` by hand. It also rewrites `shared/source/FontMetrics.mc`.
- **Keep all drawing hard-edged.** The fēnix 7's screen only has 64 colors, so anti-aliased text and shapes look smudgy. Don't turn on anti-aliasing.

## Project map

- `daily/`, `field/`, `sonar/`: one Connect IQ app per face (manifest, view, resources).
- `shared/source/`: drawing helpers (`Common.mc`), data access (`Data.mc`), icons, and touch-and-hold handling (`Hold.mc`).
- `tools/gen_fonts.py`: the bitmap font generator; source fonts are in `tools/font-src/`.

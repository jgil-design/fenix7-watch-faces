# fēnix 7 watch faces

Three custom Connect IQ watch faces for the Garmin fēnix 7 (47mm, 260×260 MIP screen), designed and built from scratch.

![Daily, Field and Sonar](docs/faces.png)

| Face | For | What it shows |
|---|---|---|
| **Daily** | Everyday wear | Date; weather, next sunrise or sunset, heart rate; clock with seconds; four rings (Body Battery, steps, active calories, battery days left); the day's high and low |
| **Field** | Fishing, camping, hiking | Date; weather with high, low and rain chance; clock; the day's sun curve with sunrise, daylight left and sunset; sea-level pressure with its 12-hour trend; wind and moon phase |
| **Sonar** | Fun | Your recent hours as a fish-finder screen (as far back as the watch keeps heart rate, up to 9 hours). The bottom is your heart rate, each fish is active calories, bait balls are steps, and the bobber goes under when you hit 500 active calories |

Touch and hold any reading to open the matching Garmin widget (weather, heart rate, Body Battery, steps, calories, battery, sunrise/sunset, barometer, calendar).

## Design notes

**Fonts that survive a 64-color screen.** The first build used anti-aliased fonts and looked smudgy on the watch: the MIP display rounds every soft edge pixel to one of its 64 colors. Everything is now drawn hard-edged (1-bit), so what the mockup shows is exactly what the watch shows. Text is Departure Mono at 11px and 22px; the clock is Michroma with a 1px stroke for low-light legibility, sized so the widest possible time (12h or 24h) always fits beside the seconds.

**Active calories without an active-calories API.** Connect IQ only exposes total calories. The faces estimate the resting burn by reading the watch's own total between 3 and 5 AM, when nearly every calorie is resting, and subtract that rate from the day's total. The lowest reading each night is kept, so a late snack run doesn't skew it.

**Ring colors that mean something (Daily).** Body Battery is green over 80, amber from 25 to 80, red under 25. Steps and calories turn into a full green ring at goal. Battery is green above 50%, amber with 3+ days left, red under 3 days.

**Sonar keeps its own history.** Garmin only gives watch faces running daily totals, so Sonar snapshots steps and total calories each hour to place fish and bait in the hour they happened. When another face was on and Sonar missed some hours, that stretch's activity is spread across those hours by heart rate, so a workout still lands roughly where it happened. The watch only keeps a few hours of heart rate history, so the screen's time span matches however far back that history goes and the bottom always runs edge to edge.

**Seconds without killing the battery.** The seconds redraw every second in low-power mode through a clipped partial update, so only that small box is touched.

## Build

Setting this up with an AI coding agent? Point it at [AGENTS.md](AGENTS.md).

Requirements: the Connect IQ SDK (installed with Garmin's SDK Manager), the fēnix 7 device files, and Java.

```sh
./build.sh
```

This builds `bin/Daily.prg`, `bin/Field.prg` and `bin/Sonar.prg`. Copy them to `GARMIN/Apps` on the watch (on a Mac, [OpenMTP](https://openmtp.ganeshrvel.com/) works) and pick the face on the watch.

The signing key lives in a `keys` folder next to the project (`../keys/watchface-key.der`), outside the repo so it can't be committed or shared by accident. Set `WATCHFACE_KEY` to use another path. `build.sh` creates one there if none exists. Keep using the same key between builds, and never commit it.

To regenerate the bitmap fonts after changing sizes or the clock weight:

```sh
pip install pillow
python3 tools/gen_fonts.py
```

## Layout

```
daily/  field/  sonar/   one Connect IQ app per face (manifest, view, resources)
shared/source/           drawing helpers, data access, icons, hold-to-open
shared/resources/fonts/  generated bitmap fonts
tools/                   font generator and source fonts
docs/                    renders
```

## License

Code is MIT. Fonts are under the SIL Open Font License 1.1 (Departure Mono by Helena Zhang, Michroma by The Michroma Project Authors).

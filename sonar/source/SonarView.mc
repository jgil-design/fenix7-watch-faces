import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.SensorHistory;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

// Sonar: your recent hours as a fish-finder screen.
//   Bottom contour  = heart rate (higher HR, shallower water)
//   Fish arches     = active calories (50 cal each up to 500, then 100 each)
//   Bait balls      = steps in that hour
//   Bobber          = goes under with FISH ON at 500 active calories
//
// Staying inside the watch's time limit
// -------------------------------------
// A watch face gets a small, fixed amount of work per redraw, and the watch
// shuts it down if it runs over. So everything under the water (bottom, bait,
// fish, hour labels) is drawn once into an off-screen picture, the "scene", and
// the normal once-a-minute redraw only pastes that picture in.
// The scene is rebuilt every 10 minutes, when the hour changes, or when the
// fish count changes. The rebuild is split into four steps on four separate
// redraws, so no redraw ever does more than one of them:
//   1. read heart rate history into minute bins
//   2. shape the bottom from those bins
//   3. lay out bait and fish (bounded slot grid)
//   4. draw the scene picture
// Until a rebuild finishes, the previous scene stays on screen.
class SonarView extends WatchUi.WatchFace {
    private var _f;
    private var _secBox = null;
    private var _ys = null;          // contour y per column
    private var _firstCol = 0;       // columns left of this have no heart rate history
    private var _hrVals = null;      // heart rate per column, used to spread unknown hours
    private var _regions = [];
    private var _seed = 1;

    // Scene state
    private var _scene = null;       // off-screen picture of everything under the water
    private var _phase = 0;          // 0 idle, 1-4 rebuild steps
    private var _sceneAt = 0;
    private var _drawn = false;      // the scene picture holds the current layout
    private var _sceneFish = -1;
    private var _sceneHour = -1;
    private var _msum = null;        // step 1 output: heart rate per minute ago
    private var _mcnt = null;
    private var _oldest = -1;
    private var _layout = null;      // step 2 output: [bait, fish, tag]
    private var _unit = null;        // precomputed points on a unit disc, for bait balls

    private const CAL_GOAL = 500;
    private const X0 = 8;
    private const XN = 212;          // "now" column
    private const SURF = 94;
    private const FLOOR = 220;
    private const SCENE_W = 208;     // X0 .. XN + 3 (the ping column)
    private const SCENE_H = 127;     // SURF .. FLOOR
    private const MAX_WINDOW = 32400; // at most 9 hours on screen
    private const MIN_WINDOW = 7200;  // at least 2 hours
    private var _window = 32400;      // set from how far back heart rate history goes
    private const CLOCK_TOP = 38;
    private const REBUILD = 600;     // seconds between scene rebuilds
    private const MAX_SAMPLES = 300;
    private const MAX_FISH = 18;
    private const CELL_W = 20;       // fish slot size
    private const CELL_H = 13;

    private const LBLUE = 0x00AAFF;
    private const BLUE = 0x0055FF;
    private const DBLUE = 0x0000AA;
    private const YELLOW = 0xFFFF00;

    function initialize() {
        WatchFace.initialize();
    }

    function onLayout(dc as Graphics.Dc) as Void {
        _f = new Fonts();
        // 40 points spread over a unit disc, reused by every bait ball.
        _seed = 4242;
        var unit = new [40];
        for (var i = 0; i < 40; i++) {
            var a = rnd(628) / 100.0;
            var r = Math.sqrt(rnd(1000) / 1000.0);
            unit[i] = [Math.cos(a) * r, Math.sin(a) * r];
        }
        _unit = unit;
        restore();
    }

    function regions() as Array {
        return _regions;
    }

    // ---- small helpers ----

    private function rnd(range as Number) as Number {
        _seed = (_seed * 1103515245 + 12345) & 0x7FFFFFFF;
        if (range <= 0) { return 0; }
        return (_seed >> 8) % range;
    }

    private function fishes(cal as Number) as Number {
        var a = cal < CAL_GOAL ? cal : CAL_GOAL;
        var b = cal > CAL_GOAL ? cal - CAL_GOAL : 0;
        return a / 50 + b / 100;
    }

    private function floorAt(x as Number) as Number {
        var ys = _ys as Array;
        var i = x - X0;
        if (i < 0) { i = 0; }
        if (i >= ys.size()) { i = ys.size() - 1; }
        return ys[i] as Number;
    }

    private function xForTime(t as Number, now as Number) as Number {
        return XN - ((now - t) * (XN - X0)) / _window;
    }

    // Whether an hour label at time t fits on screen with room to read.
    private function labelFits(t as Number, now as Number) as Boolean {
        if (t <= now - _window || t > now) { return false; }
        var x = xForTime(t, now);
        return x - 11 > X0 && x + 11 < XN && x - X0 >= _firstCol;
    }

    private function labelCount(day0 as Number, step as Number, now as Number) as Number {
        var n = 0;
        for (var t = day0; t <= now; t += step) {
            if (labelFits(t, now)) { n++; }
        }
        return n;
    }

    // ---- heart rate contour, rebuilt every 5 minutes ----

    // The watch only keeps a few hours of heart rate history (about 5.5 on a
    // fenix 7), so the screen covers exactly as far back as that history goes,
    // between MIN_WINDOW and MAX_WINDOW, and the bottom always runs edge to edge.

    // Readings are first binned by minute, then minutes are averaged into columns.
    private function readHistory(now as Number) as Void {
        var mins = MAX_WINDOW / 60;
        var msum = new [mins];
        var mcnt = new [mins];
        var oldest = -1;
        if ((Toybox has :SensorHistory) && (SensorHistory has :getHeartRateHistory)) {
            var it = SensorHistory.getHeartRateHistory({
                :period => new Time.Duration(MAX_WINDOW),
                :order => SensorHistory.ORDER_NEWEST_FIRST
            });
            var s = it.next();
            var seen = 0;
            while (s != null && seen < MAX_SAMPLES) {
                seen++;
                if (s.data != null && s.when != null && (s.data as Number) < 255) {
                    var m = (now - s.when.value()) / 60;
                    if (m >= 0 && m < mins) {
                        msum[m] = (msum[m] == null ? 0 : msum[m]) + (s.data as Number);
                        mcnt[m] = (mcnt[m] == null ? 0 : mcnt[m]) + 1;
                        if (m > oldest) { oldest = m; }
                    }
                }
                s = it.next();
            }
        }
        // The activity monitor's own heart rate log fills minutes the first missed.
        if (ActivityMonitor has :getHeartRateHistory) {
            var it2 = ActivityMonitor.getHeartRateHistory(new Time.Duration(MAX_WINDOW), true);
            var s2 = it2.next();
            var seen2 = 0;
            while (s2 != null && seen2 < 2 * MAX_SAMPLES) {
                seen2++;
                if (s2.heartRate != ActivityMonitor.INVALID_HR_SAMPLE && s2.when != null) {
                    var m = (now - s2.when.value()) / 60;
                    if (m >= 0 && m < mins && mcnt[m] == null) {
                        msum[m] = s2.heartRate;
                        mcnt[m] = 1;
                        if (m > oldest) { oldest = m; }
                    }
                }
                s2 = it2.next();
            }
        }
        _msum = msum;
        _mcnt = mcnt;
        _oldest = oldest;
    }

    // Turns the minute bins into the window, per-column heart rate and contour.
    private function buildContour(now as Number) as Void {
        var n = XN - X0;
        var mins = MAX_WINDOW / 60;
        var msum = _msum as Array;
        var mcnt = _mcnt as Array;
        var oldest = _oldest;
        var w = oldest < 0 ? MAX_WINDOW : (oldest + 1) * 60;
        if (w < MIN_WINDOW) { w = MIN_WINDOW; }
        if (w > MAX_WINDOW) { w = MAX_WINDOW; }
        _window = w;
        // Column c covers minutes-ago from w*(n-c)/n down to w*(n-c-1)/n.
        var sums = new [n];
        var counts = new [n];
        for (var c = 0; c < n; c++) {
            var mHi = (w * (n - c)) / n / 60;
            var mLo = (w * (n - c - 1)) / n / 60;
            for (var m = mLo; m < mHi && m < mins; m++) {
                if (mcnt[m] != null) {
                    sums[c] = (sums[c] == null ? 0 : sums[c]) + (msum[m] as Number);
                    counts[c] = (counts[c] == null ? 0 : counts[c]) + (mcnt[m] as Number);
                }
            }
        }
        // Fill gaps with the last known reading; lead-in uses the first one.
        var vals = new [n];
        var first = null;
        _firstCol = n;
        for (var i = 0; i < n; i++) {
            if (counts[i] != null) { first = (sums[i] as Number) / (counts[i] as Number); _firstCol = i; break; }
        }
        var last = first == null ? 64 : first;
        for (var i = 0; i < n; i++) {
            if (counts[i] != null) { last = (sums[i] as Number) / (counts[i] as Number); }
            vals[i] = last;
        }
        var ys = new [n];
        for (var i = 0; i < n; i++) {
            var tot = 0;
            var k = 0;
            for (var j = i - 8; j <= i; j++) {
                if (j >= 0) { tot += vals[j] as Number; k++; }
            }
            var hr = tot / k;
            var y = 194 - ((hr - 55) * 3) / 5;        // keeps a band at the floor for hour labels
            if (y < SURF + 30) { y = SURF + 30; }
            if (y > FLOOR - 26) { y = FLOOR - 26; }
            ys[i] = y;
        }
        _ys = ys;
        _hrVals = vals;
        _msum = null;          // free the bins
        _mcnt = null;
    }

    // ---- hourly steps and calories, from snapshots kept in storage ----
    //
    // Watch faces only get running daily totals, so Sonar records the totals the
    // first time it draws in each hour. Snapshots keep TOTAL calories and the
    // time, so active calories per stretch are (total burned) minus (resting
    // rate x time), which stays right even if the resting rate is recalibrated.
    // When Sonar wasn't running for a while (another face was on), the activity
    // from that stretch is spread over its hours, weighted by heart rate.

    // How active each hour of today looked, from the heart rate on screen.
    // One pass over the columns; hours with no heart rate get the average.
    private function hourWeights(midnight as Number, now as Number) as Array {
        var tot = new [24];
        var cnt = new [24];
        for (var k = 0; k < 24; k++) { tot[k] = 0.0; cnt[k] = 0; }
        var all = 0.0;
        var allCnt = 0;
        var vals = _hrVals;
        if (vals != null) {
            var n = (vals as Array).size();
            for (var c = _firstCol; c < n; c++) {
                var hr = (vals as Array)[c] as Number;
                var w = (hr > 60 ? hr - 60 : 0) + 2.0;
                var k = (now - _window + (c * _window) / n - midnight) / 3600;
                all += w; allCnt++;
                if (k >= 0 && k < 24) { tot[k] = (tot[k] as Float) + w; cnt[k] = (cnt[k] as Number) + 1; }
            }
        }
        var avg = allCnt > 0 ? all / allCnt : 1.0;
        var out = new [24];
        for (var k = 0; k < 24; k++) {
            out[k] = (cnt[k] as Number) > 0 ? (tot[k] as Float) / (cnt[k] as Number) : avg;
        }
        return out;
    }

    // Returns [[steps, activeCal], ...] for hours 0..23 of today (null after now).
    private function hourly(steps as Number, total as Number, now as Number) as Array {
        var g = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        var day = (g.year as Number) * 400 + (g.month as Number) * 32 + (g.day as Number);
        var h = g.hour as Number;
        var midnight = Time.today().value();
        var store = Application.Storage.getValue("sonar2");
        var snaps;
        if (store == null || (store as Array)[0] != day) {
            snaps = new [24];
            snaps[0] = [0, 0, midnight];
        } else {
            snaps = (store as Array)[1] as Array;
        }
        if (snaps[h] == null) {
            snaps[h] = [steps, total, now];
            Application.Storage.setValue("sonar2", [day, snaps]);
        }
        var rate = Data.restingPerDay(total, now - midnight);
        var perSec = rate == null ? 0.0 : (rate as Float) / 86400.0;

        var hw = hourWeights(midnight, now);
        var out = new [24];
        for (var i = 0; i <= h; i++) { out[i] = [0, 0]; }
        var p = 0;
        while (p <= h) {
            if (snaps[p] == null) { p++; continue; }
            // The next snapshot, or "now" if this is the latest.
            var j = p + 1;
            while (j <= h && snaps[j] == null) { j++; }
            var a = snaps[p] as Array;
            var e = (j <= h) ? snaps[j] as Array : [steps, total, now];
            var ds = (e[0] as Number) - (a[0] as Number);
            var dcal = ((e[1] as Number) - (a[1] as Number) - perSec * ((e[2] as Number) - (a[2] as Number))).toNumber();
            if (ds < 0) { ds = 0; }
            if (dcal < 0) { dcal = 0; }
            // Spread over hours p..j-1 by heart rate, keeping the totals exact.
            var wsum = 0.0;
            var ws = new [j - p];
            for (var k = p; k < j; k++) { ws[k - p] = hw[k] as Float; wsum += ws[k - p] as Float; }
            var accW = 0.0;
            var gaveS = 0;
            var gaveC = 0;
            for (var k = p; k < j; k++) {
                accW += ws[k - p] as Float;
                var upS = (ds * accW / wsum).toNumber();
                var upC = (dcal * accW / wsum).toNumber();
                if (k == j - 1) { upS = ds; upC = dcal; }
                out[k] = [upS - gaveS, upC - gaveC];
                gaveS = upS;
                gaveC = upC;
            }
            p = j;
        }
        return out;
    }

    // ---- the scene, rebuilt in steps ----

    private function newScene() {
        var opts = {
            :width => SCENE_W,
            :height => SCENE_H,
            :palette => [C.BLACK, LBLUE, BLUE, DBLUE, C.RED, C.AMBER, YELLOW, C.DARK]
        };
        if (Graphics has :createBufferedBitmap) {
            return Graphics.createBufferedBitmap(opts);
        }
        return new Graphics.BufferedBitmap(opts);
    }

    // True when the watch has reclaimed the picture's memory.
    private function sceneLost() as Boolean {
        return _scene != null && (_scene has :get) && _scene.get() == null;
    }

    // The layout is saved so that coming back to the face (which restarts it)
    // can redraw the last picture at once instead of rebuilding from scratch.
    private function save() as Void {
        Application.Storage.setValue("sonarScene",
            [_ys, _firstCol, _window, _layout, _sceneAt, _sceneFish, _sceneHour]);
    }

    private function restore() as Void {
        var v = Application.Storage.getValue("sonarScene");
        if (!(v instanceof Array) || (v as Array).size() != 7) { return; }
        var a = v as Array;
        var at = a[4];
        if (!(at instanceof Number) || Time.now().value() - (at as Number) > 3600) { return; }
        _ys = a[0];
        _firstCol = a[1];
        _window = a[2];
        _layout = a[3];
        _sceneAt = at as Number;
        _sceneFish = a[5];
        _sceneHour = a[6];
    }

    // The scene's drawing surface, or null if the watch reclaimed it.
    private function sceneDc() {
        if (_scene == null) { _scene = newScene(); }
        var bmp = _scene;
        if (bmp has :get) {
            bmp = bmp.get();
            if (bmp == null) {
                _scene = newScene();
                bmp = _scene.get();
            }
        }
        return bmp == null ? null : bmp.getDc();
    }

    // Step 3: hourly bookkeeping, then where bait and fish go. No drawing.
    private function layout(dc as Graphics.Dc, f as Fonts, now as Number, steps as Number, total as Number) as Void {
        var hrs = hourly(steps, total, now);
        var midnight = Time.today().value();
        var g = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        var curH = g.hour as Number;
        var day = (g.month as Number) * 32 + (g.day as Number);

        // Where each hour sits on screen (null when it has scrolled off).
        var cx = new [24];
        for (var h = 0; h <= curH; h++) {
            var t0 = midnight + h * 3600;
            var t1 = (h == curH) ? now : t0 + 3600;
            var x = xForTime((t0 + t1) / 2, now);
            if (x >= X0 + 6 && hrs[h] != null) { cx[h] = x; }
        }

        // Bait balls: [x, y, rx, ry, dots, first unit point, floor y]
        var bait = [];
        for (var h = 0; h <= curH; h++) {
            if (cx[h] == null) { continue; }
            var n = ((hrs[h] as Array)[0]) as Number;
            if (n < 300) { continue; }
            _seed = day * 997 + h * 31 + 5;
            var x0 = cx[h] as Number;
            var fl = floorAt(x0);
            var rx = 4 + n / 300; if (rx > 14) { rx = 14; }
            var ry = 2 + n / 700; if (ry > 6) { ry = 6; }
            var dots = n / 50; if (dots > 40) { dots = 40; }
            bait.add([x0, fl - 10 - rnd(11), rx, ry, dots, rnd(40), fl]);
        }

        // Fish per hour from the running total, so they add up to the day's count.
        var counts = new [24];
        var cum = 0;
        var best = -1;
        var bestCal = 0;
        for (var h = 0; h <= curH; h++) {
            var c = (hrs[h] == null) ? 0 : ((hrs[h] as Array)[1]) as Number;
            counts[h] = fishes(cum + c) - fishes(cum);
            cum += c;
            if (cx[h] != null && c > bestCal) { bestCal = c; best = h; }
        }

        // The best hour's fish gets a tag with its calories.
        var fish = [];
        var tag = null;
        if (best >= 0 && (counts[best] as Number) > 0) {
            var lab = bestCal.toString() + " CAL";
            var tw = 16 + dc.getTextWidthInPixels(lab, f.s);
            var bx = (cx[best] as Number) - 8;
            if (bx > XN - 16 - tw) { bx = XN - 16 - tw; }      // clear of the bobber line
            if (bx < 72) { bx = 72; }                        // clear of the BPM readout
            var by = SURF + 34;
            tag = [bx - 2, by - 16, bx + tw + 2, by - 3, bx, by, lab];
            fish.add([bx + 8, by, true]);
            counts[best] = (counts[best] as Number) - 1;
        }

        // Other fish take slots in a coarse grid, one per slot, searching outward
        // from their hour. The work is bounded by the number of slots.
        var gw = (XN - X0) / CELL_W;
        var y0 = SURF + 24;
        var gh = (FLOOR - 30 - y0) / CELL_H;
        var taken = new [gw * gh];
        for (var gy = 0; gy < gh; gy++) {
            for (var gx = 0; gx < gw; gx++) {
                var x = X0 + gx * CELL_W + CELL_W / 2;
                var y = y0 + gy * CELL_H;
                var blocked = y + 6 > floorAt(x) - 14              // too close to the bottom
                    || (x < 70 && y < 150)                          // BPM readout
                    || (x > XN - 22 && y < SURF + 40);              // bobber line
                if (tag != null && x >= (tag[0] as Number) - 12 && x <= (tag[2] as Number) + 12
                    && y >= (tag[1] as Number) - 8 && y <= (tag[3] as Number) + 8) { blocked = true; }
                taken[gy * gw + gx] = blocked;
            }
        }
        for (var h = 0; h <= curH && fish.size() < MAX_FISH; h++) {
            if (cx[h] == null) { continue; }
            var home = ((cx[h] as Number) - X0) / CELL_W;
            if (home >= gw) { home = gw - 1; }
            for (var k = 0; k < (counts[h] as Number) && fish.size() < MAX_FISH; k++) {
                _seed = day * 1009 + h * 53 + k * 7 + 1;
                var r0 = rnd(gh);
                var found = -1;
                for (var d = 0; d < 2 * gw && found < 0; d++) {
                    var gx = home + ((d % 2 == 0) ? d / 2 : -(d + 1) / 2);   // 0, -1, +1, -2 ...
                    if (gx < 0 || gx >= gw) { continue; }
                    for (var r = 0; r < gh; r++) {
                        var idx = ((r0 + r) % gh) * gw + gx;
                        if (taken[idx] != true) { found = idx; break; }
                    }
                }
                if (found < 0) { break; }                          // no free slot left
                taken[found] = true;
                fish.add([X0 + (found % gw) * CELL_W + CELL_W / 2 + rnd(5) - 2,
                          y0 + (found / gw) * CELL_H + rnd(3), false]);
            }
        }
        _layout = [bait, fish, tag];
    }

    // Step 4: draw everything under the water into the scene picture.
    // Scene coordinates are screen coordinates minus (X0, SURF).
    private function render(f as Fonts, now as Number) as Boolean {
        var sd = sceneDc();
        if (sd == null || _ys == null || _layout == null) { return false; }
        var dc = sd as Graphics.Dc;
        dc.setColor(C.BLACK, C.BLACK);
        dc.clear();
        var ox = X0;
        var oy = SURF;

        // Surface clutter
        _seed = 77;
        for (var x = X0; x < XN; x++) {
            for (var y = SURF; y < SURF + 3; y++) {
                if (rnd(100) < (y < SURF + 2 ? 35 : 10)) {
                    dc.setColor(y > SURF + 1 ? DBLUE : LBLUE, Graphics.COLOR_TRANSPARENT);
                    dc.drawPoint(x - ox, y - oy);
                }
            }
        }

        // Bottom
        for (var x = X0; x < XN; x++) {
            var y = floorAt(x);
            if (x - X0 < _firstCol) {
                if (x % 3 == 0) {
                    dc.setColor(C.DARK, Graphics.COLOR_TRANSPARENT);
                    dc.drawPoint(x - ox, y - oy);
                }
                continue;
            }
            dc.setColor(C.RED, Graphics.COLOR_TRANSPARENT);
            dc.drawLine(x - ox, y - oy, x - ox, y + 3 - oy);
            dc.setColor(C.AMBER, Graphics.COLOR_TRANSPARENT);
            dc.drawLine(x - ox, y + 3 - oy, x - ox, y + 6 - oy);
            dc.setColor(BLUE, Graphics.COLOR_TRANSPARENT);
            dc.drawLine(x - ox, y + 6 - oy, x - ox, y + 14 - oy);
            dc.setColor(DBLUE, Graphics.COLOR_TRANSPARENT);
            dc.drawLine(x - ox, y + 14 - oy, x - ox, FLOOR - oy);
        }

        // Ping column at "now"
        var yb = floorAt(XN - 1);
        dc.setColor(LBLUE, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(XN + 1 - ox, 0, 3, 4);
        dc.setColor(C.RED, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(XN + 1 - ox, yb - oy, 3, 3);
        dc.setColor(C.AMBER, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(XN + 1 - ox, yb + 3 - oy, 3, 3);
        dc.setColor(DBLUE, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(XN + 1 - ox, yb + 6 - oy, 3, FLOOR - yb - 6);

        // Hour labels: every 3 hours when that shows at least two, else 2, else 1.
        var day0 = Time.today().value() - 86400;
        var spacings = [3, 2, 1];
        var step = 1;
        for (var si = 0; si < 3; si++) {
            if (labelCount(day0, (spacings[si] as Number) * 3600, now) >= 2) { step = spacings[si] as Number; break; }
        }
        for (var t = day0; t <= now; t += step * 3600) {
            if (labelFits(t, now)) {
                var hr24 = ((t - day0) / 3600) % 24;
                var h12 = hr24 % 12;
                var lab = (h12 == 0 ? 12 : h12).toString() + (hr24 < 12 ? "A" : "P");
                Draw.s(dc, f, xForTime(t, now) - ox, FLOOR - 6 - oy, lab, LBLUE, Graphics.TEXT_JUSTIFY_CENTER);
            }
        }

        // Bait balls
        var lay = _layout as Array;
        var bait = lay[0] as Array;
        var unit = _unit as Array;
        for (var i = 0; i < bait.size(); i++) {
            var b = bait[i] as Array;
            var x0 = b[0] as Number;
            var cy = b[1] as Number;
            var rx = b[2] as Number;
            var ry = b[3] as Number;
            var dots = b[4] as Number;
            var first = b[5] as Number;
            var fl = b[6] as Number;
            for (var k = 0; k < dots; k++) {
                var u = unit[(first + k) % 40] as Array;
                var px = x0 + ((u[0] as Float) * rx).toNumber();
                var py = cy + ((u[1] as Float) * ry).toNumber();
                if (py < fl - 2) {
                    dc.setColor(k % 5 < 3 ? LBLUE : BLUE, Graphics.COLOR_TRANSPARENT);
                    dc.drawPoint(px - ox, py - oy);
                }
            }
        }

        // Fish and the best-hour tag
        var fish = lay[1] as Array;
        for (var i = 0; i < fish.size(); i++) {
            var fsh = fish[i] as Array;
            arch(dc, (fsh[0] as Number) - ox, (fsh[1] as Number) - oy, fsh[2] as Boolean);
        }
        var tag = lay[2];
        if (tag != null) {
            var tg = tag as Array;
            Icons.draw(dc, :fish, (tg[4] as Number) - ox, (tg[5] as Number) - 10 - oy, C.AMBER, null);
            Draw.s(dc, f, (tg[4] as Number) + 17 - ox, (tg[5] as Number) - 10 - oy, tg[6] as String, C.AMBER, Graphics.TEXT_JUSTIFY_LEFT);
        }
        return true;
    }

    // ---- the once-a-minute redraw ----

    function onUpdate(dc as Graphics.Dc) as Void {
        var f = _f as Fonts;
        var now = Time.now().value();
        var is24 = Data.is24();
        var regions = [];

        var am = ActivityMonitor.getInfo();
        var steps = (am.steps == null) ? 0 : am.steps as Number;
        var total = (am.calories == null) ? 0 : am.calories as Number;
        var calN = Data.activeCalories();
        var cal = (calN == null) ? 0 : calN;
        var hourNow = System.getClockTime().hour;

        var stale = _sceneAt == 0 || now - _sceneAt > REBUILD
            || fishes(cal) != _sceneFish || hourNow != _sceneHour;

        if (_phase == 0 && _layout != null && (!_drawn || sceneLost())) {
            // Coming back to the face (or the watch reclaimed the picture):
            // redraw the saved layout right away so nothing flashes. This is
            // only drawing; the expensive steps are skipped.
            _drawn = render(f, now);
            if (stale) { WatchUi.requestUpdate(); }
        } else if (_phase == 0 && stale) {
            _phase = 1;
        }
        // At most one rebuild step per redraw.
        if (_phase == 1) {
            readHistory(now);
            _phase = 2;
            WatchUi.requestUpdate();
        } else if (_phase == 2) {
            buildContour(now);
            _phase = 3;
            WatchUi.requestUpdate();
        } else if (_phase == 3) {
            layout(dc, f, now, steps, total);
            _phase = 4;
            WatchUi.requestUpdate();
        } else if (_phase == 4) {
            _drawn = render(f, now);
            if (_drawn) {
                _sceneAt = now;
                _sceneFish = fishes(cal);
                _sceneHour = hourNow;
                save();
            }
            _phase = 0;
        }

        dc.clearClip();
        dc.setColor(C.BLACK, C.BLACK);
        dc.clear();

        Draw.date(dc, f, 24);
        regions.add([60, 8, 200, 34, Hold.CALENDAR]);

        _secBox = Seg.clock(dc, f, CLOCK_TOP, is24);

        // Air temperature in the corner left of the clock.
        var cc = Data.conditions();
        Icons.draw(dc, Data.conditionIcon(cc != null ? cc.condition : null), 37, 50, C.GREY, null);
        Draw.s(dc, f, 43, 67, Data.temp(cc != null ? cc.temperature : null) + "°", C.WHITE, Graphics.TEXT_JUSTIFY_CENTER);
        regions.add([14, 36, 64, 82, Hold.CURRENT_WEATHER]);

        // Everything under the water comes from the scene picture.
        if (_drawn && _scene != null) {
            dc.drawBitmap(X0, SURF, _scene);
        } else {
            dc.setColor(LBLUE, Graphics.COLOR_TRANSPARENT);
            dc.drawLine(X0, SURF, XN, SURF);
        }

        // Depth scale
        var marks = [[126, "10"], [158, "20"], [190, "30"]];
        for (var i = 0; i < 3; i++) {
            var m = marks[i] as Array;
            dc.setColor(C.DARK, Graphics.COLOR_TRANSPARENT);
            dc.drawLine(XN + 6, m[0] as Number, XN + 9, m[0] as Number);
            Draw.s(dc, f, XN + 10, m[0] as Number, m[1] as String, C.DARK, Graphics.TEXT_JUSTIFY_LEFT);
        }

        drawBobber(dc, f, cal >= CAL_GOAL);

        // Heart rate as the depth readout
        var hr = Data.heartRate();
        Draw.m(dc, f, 22, 118, hr == null ? "--" : hr.toString(), C.WHITE, Graphics.TEXT_JUSTIFY_LEFT);
        Icons.draw(dc, :heart, 22, 133, C.GREY, null);
        Draw.s(dc, f, 34, 133, "BPM", C.GREY, Graphics.TEXT_JUSTIFY_LEFT);

        // Bottom row: fish (calories), steps, battery days
        var days = Data.batteryDays();
        var ext = Draw.row(dc, f, 130, 233, [
            [:m, fishes(cal).toString(), C.AMBER],
            [:s, "FISH", C.GREY],
            [:gap, 6],
            [:s, Fmt.kilo(steps) + "K", C.GREY],
            [:gap, 6],
            [:s, (days == null ? "--" : days.toString()) + "D", C.GREY]
        ], 4);
        // Hold targets, most specific first: the first match wins.
        regions.add([0, 100, 84, 152, Hold.HEART_RATE]);
        regions.add([(ext[0] as Array)[0] - 16, 214, (ext[2] as Array)[0] + 3, 260, Hold.CALORIES]);
        regions.add([(ext[2] as Array)[0] + 3, 214, (ext[4] as Array)[0] + 3, 260, Hold.STEPS]);
        regions.add([(ext[4] as Array)[0] + 3, 214, (ext[5] as Array)[1] + 16, 260, Hold.BATTERY]);
        regions.add([0, SURF, 260, 214, Hold.CALORIES]);

        _regions = regions;
    }

    // A sonar fish arch with its top at y: yellow with a red core.
    private function arch(dc as Graphics.Dc, cx as Number, y as Number, big as Boolean) as Void {
        var r = big ? 13 : 9;
        dc.setPenWidth(2);
        dc.setColor(YELLOW, Graphics.COLOR_TRANSPARENT);
        dc.drawArc(cx, y + r, r, Graphics.ARC_COUNTER_CLOCKWISE, 40, 140);
        dc.setPenWidth(1);
        dc.setColor(C.RED, Graphics.COLOR_TRANSPARENT);
        dc.drawArc(cx, y + r + 1, r - 2, Graphics.ARC_COUNTER_CLOCKWISE, 50, 130);
    }

    private function drawBobber(dc as Graphics.Dc, f as Fonts, under as Boolean) as Void {
        var bx = XN - 8;
        var by = SURF - 1;
        if (under) {
            dc.setColor(C.WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawLine(bx, by - 6, bx, by + 2);
            dc.setColor(LBLUE, Graphics.COLOR_TRANSPARENT);
            dc.drawArc(bx, by + 1, 5, Graphics.ARC_COUNTER_CLOCKWISE, 0, 180);
            dc.drawArc(bx, by + 1, 9, Graphics.ARC_COUNTER_CLOCKWISE, 0, 180);
            dc.setColor(C.RED, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(bx, by + 9, 3);
            Draw.s(dc, f, bx - 8, by + 10, "FISH ON", C.AMBER, Graphics.TEXT_JUSTIFY_RIGHT);
        } else {
            dc.setColor(C.WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawLine(bx, by - 9, bx, by - 5);
            dc.fillCircle(bx, by - 3, 4);
            dc.setColor(C.RED, Graphics.COLOR_TRANSPARENT);
            dc.setClip(bx - 4, by - 7, 9, 4);
            dc.fillCircle(bx, by - 3, 4);
            dc.clearClip();
            dc.setColor(C.DARK, Graphics.COLOR_TRANSPARENT);
            for (var y = by + 3; y < by + 26; y += 3) { dc.drawPoint(bx, y); }
            dc.setColor(C.GREY, Graphics.COLOR_TRANSPARENT);
            dc.drawArc(bx - 1, by + 27, 2, Graphics.ARC_COUNTER_CLOCKWISE, 180, 0);
        }
    }

    function onPartialUpdate(dc as Graphics.Dc) as Void {
        Draw.partialSeconds(dc, _f as Fonts, _secBox);
    }

    function onExitSleep() as Void {
        WatchUi.requestUpdate();
    }

    function onEnterSleep() as Void {
        WatchUi.requestUpdate();
    }
}


// Seven-segment LCD clock with amber Departure Mono seconds centered beside it.
module Seg {
    const W = 26;
    const H = 42;
    const T = 4;
    const GAP = 6;

    // a..g as bit flags per digit
    const MASKS = [0x3F, 0x06, 0x5B, 0x4F, 0x66, 0x6D, 0x7D, 0x07, 0x7F, 0x6F];

    function digit(dc as Graphics.Dc, x as Number, y as Number, d as Number) as Void {
        var m = MASKS[d] as Number;
        var k = T / 2;
        var mid = H / 2;
        if ((m & 0x01) != 0) { hz(dc, x, y + k, k); }            // a
        if ((m & 0x02) != 0) { vt(dc, x + W - k - 1, y, y + mid, k); }       // b
        if ((m & 0x04) != 0) { vt(dc, x + W - k - 1, y + mid, y + H, k); }   // c
        if ((m & 0x08) != 0) { hz(dc, x, y + H - k - 1, k); }    // d
        if ((m & 0x10) != 0) { vt(dc, x + k, y + mid, y + H, k); }           // e
        if ((m & 0x20) != 0) { vt(dc, x + k, y, y + mid, k); }               // f
        if ((m & 0x40) != 0) { hz(dc, x, y + mid, k); }          // g
    }

    function hz(dc as Graphics.Dc, x as Number, yy as Number, k as Number) as Void {
        dc.fillPolygon([[x + k + 1, yy], [x + T + 1, yy - k], [x + W - T - 1, yy - k], [x + W - k - 1, yy],
                        [x + W - T - 1, yy + k], [x + T + 1, yy + k]]);
    }

    function vt(dc as Graphics.Dc, xx as Number, y0 as Number, y1 as Number, k as Number) as Void {
        dc.fillPolygon([[xx, y0 + k + 1], [xx + k, y0 + T + 1], [xx + k, y1 - T - 1], [xx, y1 - k - 1],
                        [xx - k, y1 - T - 1], [xx - k, y0 + T + 1]]);
    }

    // Returns the seconds box for partial updates.
    function clock(dc as Graphics.Dc, f as Fonts, top as Number, is24 as Boolean) as Array {
        var ct = System.getClockTime();
        var hh = Fmt.hourString(ct.hour, is24);
        var digits = [];
        if (hh.length() < 2) { digits.add(-1); }
        for (var i = 0; i < hh.length(); i++) { digits.add(hh.substring(i, i + 1).toNumber()); }
        digits.add(ct.min / 10);
        digits.add(ct.min % 10);
        var secW = dc.getTextWidthInPixels("00", f.m);
        var total = 4 * W + 3 * GAP + 8 + 6 + secW;
        var x = 130 - total / 2;
        dc.setColor(C.WHITE, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < 4; i++) {
            var d = digits[i] as Number;
            if (d >= 0) { digit(dc, x, top, d); }
            x += W + GAP;
            if (i == 1) {
                dc.setColor(C.GREY, Graphics.COLOR_TRANSPARENT);
                dc.fillRectangle(x - 1, top + 11, 5, 5);
                dc.fillRectangle(x - 1, top + 27, 5, 5);
                dc.setColor(C.WHITE, Graphics.COLOR_TRANSPARENT);
                x += 8;
            }
        }
        x += 6 - GAP;
        var cy = top + H / 2;
        Draw.m(dc, f, x, cy, ct.sec.format("%02d"), C.AMBER, Graphics.TEXT_JUSTIFY_LEFT);
        return [x, cy + FM.M_CAP / 2 - FM.M_BASE, secW];
    }
}

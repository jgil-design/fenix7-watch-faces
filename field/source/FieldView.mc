import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

// Field (v13A, for fishing): date, weather with high/low and rain chance,
// Michroma clock, the day's sun curve, sunrise / daylight left / sunset,
// sea-level pressure with a 12-hour trend line, then wind and moon phase.
class FieldView extends WatchUi.WatchFace {
    private var _f;
    private var _secBox = null;
    private var _sun = null;
    private var _sunAt = 0;
    private var _press = null;
    private var _pressAt = 0;
    private var _regions = [];

    private const Y_DATE = 32;
    private const Y_INFO = 52;
    private const Y_TIME_BASE = 105;
    private const SUN_TOP = 124;
    private const SUN_BOT = 152;
    private const X0 = 24;
    private const X1 = 236;
    private const Y_SUN_VAL = 170;
    private const Y_SUN_LAB = 186;
    private const Y_PRESS = 208;
    private const Y_BOTTOM = 234;

    function initialize() {
        WatchFace.initialize();
    }

    function onLayout(dc as Graphics.Dc) as Void {
        _f = new Fonts();
    }

    function regions() as Array {
        return _regions;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var f = _f as Fonts;
        var now = Time.now().value();
        var is24 = Data.is24();
        var regions = [];
        dc.clearClip();
        dc.setColor(C.BLACK, C.BLACK);
        dc.clear();

        Draw.date(dc, f, Y_DATE);
        regions.add([75, Y_DATE - 12, 185, Y_DATE + 8, Hold.CALENDAR]);

        var cc = Data.conditions();
        Draw.row(dc, f, 130, Y_INFO, [
            [:icon, Data.conditionIcon(cc != null ? cc.condition : null), C.GREY],
            [:s, Data.temp(cc != null ? cc.temperature : null) + "°", C.GREY],
            [:s, "H", C.AMBER],
            [:s, Data.temp(cc != null ? cc.highTemperature : null), C.GREY],
            [:s, "L", C.AMBER],
            [:s, Data.temp(cc != null ? cc.lowTemperature : null), C.GREY],
            [:gap, 3], [:icon, :dot, C.GREY], [:gap, 3],
            [:icon, :drop, C.GREY],
            [:s, Data.rain(cc), C.GREY]
        ], 4);
        regions.add([30, Y_INFO - 12, 230, Y_INFO + 12, Hold.CURRENT_WEATHER]);

        _secBox = Draw.time(dc, f, Y_TIME_BASE, is24);

        if (now - _sunAt > 600) { _sun = Data.sunTimes(); _sunAt = now; }
        var sunType = drawSun(dc, f, now, is24);
        regions.add([18, SUN_TOP - 6, 242, Y_SUN_LAB + 8, sunType]);

        if (_press == null || now - _pressAt > 300) { _press = Data.pressureSeries(); _pressAt = now; }
        drawPressure(dc, f);
        regions.add([40, Y_PRESS - 12, 220, Y_PRESS + 18, Hold.SEA_LEVEL_PRESSURE]);

        var moon = Data.moon();
        var ext = Draw.row(dc, f, 130, Y_BOTTOM, [
            [:icon, :wind, C.GREY],
            [:s, Data.wind(cc), C.GREY],
            [:gap, 3], [:icon, :dot, C.GREY], [:gap, 3],
            [:icon, :moon, C.GREY, moon],
            [:s, moon[2] as String, C.GREY]
        ], 4);
        regions.add([(ext[0] as Array)[0] - 8, Y_BOTTOM - 10, (ext[3] as Array)[0], Y_BOTTOM + 12, Hold.CURRENT_WEATHER]);

        _regions = regions;
    }

    private function hoursOf(m as Time.Moment) as Float {
        var g = Gregorian.info(m, Time.FORMAT_SHORT);
        return (g.hour as Number) + (g.min as Number) / 60.0;
    }

    private function cx(t as Float) as Number {
        return (X0 + t * (X1 - X0) / 24.0).toNumber();
    }

    private function cy(t as Float, noon as Float) as Number {
        var mid = (SUN_TOP + SUN_BOT) / 2.0;
        var amp = (SUN_BOT - SUN_TOP) / 2.0;
        return (mid - amp * Math.cos(2.0 * Math.PI * (t - noon) / 24.0)).toNumber();
    }

    private function curve(dc as Graphics.Dc, t0 as Float, t1 as Float, noon as Float, dashed as Boolean) as Void {
        var t = t0;
        var on = true;
        while (t < t1) {
            var tn = t + 0.25;
            if (tn > t1) { tn = t1; }
            if (!dashed || on) { dc.drawLine(cx(t), cy(t, noon), cx(tn), cy(tn, noon)); }
            on = !on;
            t = tn;
        }
    }

    // Draws the curve and the RISE / LEFT / SET row. Returns which widget a
    // hold on this area should open.
    private function drawSun(dc as Graphics.Dc, f as Fonts, now as Number, is24 as Boolean) as Number {
        if (_sun == null) {
            dc.setColor(C.GREY, Graphics.COLOR_TRANSPARENT);
            dc.drawLine(X0, 138, X1, 138);
            Draw.s(dc, f, 130, Y_SUN_VAL, "WAITING FOR LOCATION", C.GREY, Graphics.TEXT_JUSTIFY_CENTER);
            return Hold.SUNSET;
        }
        var rise = _sun[:rise] as Time.Moment;
        var set = _sun[:set] as Time.Moment;
        var rh = hoursOf(rise);
        var sh = hoursOf(set);
        var noon = (rh + sh) / 2.0;
        var ct = System.getClockTime();
        var nh = ct.hour + ct.min / 60.0;

        dc.setPenWidth(1);
        dc.setColor(C.GREY, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(X0, cy(rh, noon), X1, cy(rh, noon));
        curve(dc, 0.0, rh, noon, true);
        curve(dc, sh, 24.0, noon, true);
        var split = nh < rh ? rh : (nh > sh ? sh : nh);
        curve(dc, rh, split, noon, false);
        dc.setPenWidth(2);
        dc.setColor(C.WHITE, Graphics.COLOR_TRANSPARENT);
        curve(dc, split, sh, noon, false);
        dc.setPenWidth(1);
        var sx = cx(nh);
        var sy = cy(nh, noon);
        dc.setColor(C.BLACK, C.BLACK);
        dc.fillCircle(sx, sy, 6);
        dc.setColor(C.AMBER, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(sx, sy, 4);

        var day = now >= rise.value() && now < set.value();
        var midVal = "--";
        var midLab = "LEFT";
        if (day) {
            midVal = Fmt.duration(set.value() - now);
        } else {
            var next = (now < rise.value()) ? rise : _sun[:nextRise];
            if (next != null) { midVal = Fmt.duration((next as Time.Moment).value() - now); }
            midLab = "TO RISE";
        }
        Draw.m(dc, f, 62, Y_SUN_VAL, Fmt.clock(rise, is24), C.WHITE, Graphics.TEXT_JUSTIFY_CENTER);
        Draw.m(dc, f, 130, Y_SUN_VAL, midVal, C.AMBER, Graphics.TEXT_JUSTIFY_CENTER);
        Draw.m(dc, f, 198, Y_SUN_VAL, Fmt.clock(set, is24), C.WHITE, Graphics.TEXT_JUSTIFY_CENTER);
        Draw.s(dc, f, 62, Y_SUN_LAB, "RISE", C.GREY, Graphics.TEXT_JUSTIFY_CENTER);
        Draw.s(dc, f, 130, Y_SUN_LAB, midLab, C.GREY, Graphics.TEXT_JUSTIFY_CENTER);
        Draw.s(dc, f, 198, Y_SUN_LAB, "SET", C.GREY, Graphics.TEXT_JUSTIFY_CENTER);
        return day ? Hold.SUNSET : Hold.SUNRISE;
    }

    // Pressure reading with its 3-hour trend arrow, then a 12-hour line.
    private function drawPressure(dc as Graphics.Dc, f as Fonts) as Void {
        Icons.draw(dc, :gauge, 52, Y_PRESS, C.GREY, null);
        var p = Data.pressure();
        if (p == null) {
            Draw.m(dc, f, 66, Y_PRESS, "--", C.WHITE, Graphics.TEXT_JUSTIFY_LEFT);
        } else {
            var str = p[0] as String;
            Draw.m(dc, f, 66, Y_PRESS, str, C.WHITE, Graphics.TEXT_JUSTIFY_LEFT);
            var w = dc.getTextWidthInPixels(str, f.m);
            Icons.draw(dc, p[2] as Symbol, 66 + w + 4, Y_PRESS, C.AMBER, null);
        }

        var vals = _press;
        if (vals == null) { return; }
        var arr = vals as Array;
        var n = arr.size();
        var lo = arr[0] as Float;
        var hi = lo;
        for (var i = 1; i < n; i++) {
            var v = arr[i] as Float;
            if (v < lo) { lo = v; }
            if (v > hi) { hi = v; }
        }
        // At least 2 hPa of vertical range so small wobbles stay flat.
        if (hi - lo < 200.0) { var c = (hi + lo) / 2.0; lo = c - 100.0; hi = c + 100.0; }
        var x0 = 152;
        var w2 = 52;
        var h = 12;
        var px = 0;
        var py = 0;
        dc.setColor(C.WHITE, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < n; i++) {
            var x = x0 + (i * (w2 - 1)) / (n - 1);
            var y = (Y_PRESS + h / 2 - ((arr[i] as Float) - lo) / (hi - lo) * h).toNumber();
            if (i > 0) { dc.drawLine(px, py, x, y); }
            px = x;
            py = y;
        }
        dc.setColor(C.AMBER, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(px, py, 2);
        Draw.s(dc, f, x0, Y_PRESS + 13, "12H", C.GREY, Graphics.TEXT_JUSTIFY_LEFT);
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

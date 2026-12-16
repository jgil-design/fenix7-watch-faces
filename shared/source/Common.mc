import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

// Palette. Every value is one of the fenix 7 screen's 64 colors.
module C {
    const WHITE = 0xFFFFFF;
    const GREY = 0xAAAAAA;
    const DARK = 0x555555;
    const BLACK = 0x000000;
    const AMBER = 0xFFAA00;
    const GREEN = 0x55FF55;
    const RED = 0xFF0000;
}

// Departure Mono at 11px (s) and 22px (m), Michroma for the clock.
class Fonts {
    var s;
    var m;
    var time;

    function initialize() {
        s = WatchUi.loadResource(Rez.Fonts.SFont);
        m = WatchUi.loadResource(Rez.Fonts.MFont);
        time = WatchUi.loadResource(Rez.Fonts.TimeFont);
    }
}

module Fmt {
    function commas(n as Number) as String {
        var neg = n < 0;
        if (neg) { n = -n; }
        var s = n.toString();
        var out = "";
        var len = s.length();
        for (var i = 0; i < len; i++) {
            if (i > 0 && (len - i) % 3 == 0) { out += ","; }
            out += s.substring(i, i + 1);
        }
        return neg ? "-" + out : out;
    }

    // Thousands for ring values: 8412 -> "8.4", 12400 -> "12".
    function kilo(n as Number) as String {
        if (n >= 10000) { return (n / 1000).toString(); }
        return (n / 1000.0).format("%.1f");
    }

    function hourString(h as Number, is24 as Boolean) as String {
        if (is24) { return h.format("%02d"); }
        var h12 = h % 12;
        return (h12 == 0 ? 12 : h12).toString();
    }

    function clock(m as Time.Moment, is24 as Boolean) as String {
        var g = Gregorian.info(m, Time.FORMAT_SHORT);
        return hourString(g.hour as Number, is24) + ":" + (g.min as Number).format("%02d");
    }

    function duration(secs as Number) as String {
        if (secs < 0) { secs = 0; }
        var mins = secs / 60;
        return (mins / 60).toString() + ":" + (mins % 60).format("%02d");
    }

    function compass(deg as Number) as String {
        var dirs = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"];
        return dirs[((deg + 22) % 360) / 45] as String;
    }
}

module Draw {
    // Text placed so its capital letters are centered on cy.
    function s(dc as Graphics.Dc, f as Fonts, x as Number, cy as Number, str as String, color as Number, just as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, cy + FM.S_CAP / 2 - FM.S_BASE, f.s, str, just);
    }

    function m(dc as Graphics.Dc, f as Fonts, x as Number, cy as Number, str as String, color as Number, just as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, cy + FM.M_CAP / 2 - FM.M_BASE, f.m, str, just);
    }

    // A centered row. Items: [:s, text, color] [:m, text, color]
    // [:icon, symbol, color, value] [:gap, px]. Returns each item's [x0, x1].
    function row(dc as Graphics.Dc, f as Fonts, cx as Number, cy as Number, items as Array, gap as Number) as Array {
        var n = items.size();
        var widths = new [n];
        var total = 0;
        for (var i = 0; i < n; i++) {
            var it = items[i] as Array;
            var w = 0;
            if (it[0] == :s) { w = dc.getTextWidthInPixels(it[1] as String, f.s); }
            else if (it[0] == :m) { w = dc.getTextWidthInPixels(it[1] as String, f.m); }
            else if (it[0] == :gap) { w = it[1] as Number; }
            else { w = Icons.width(it[1] as Symbol); }
            widths[i] = w;
            total += w;
            if (i > 0) { total += gap; }
        }
        var x = cx - total / 2;
        var ext = new [n];
        for (var i = 0; i < n; i++) {
            var it = items[i] as Array;
            if (it[0] == :s) { s(dc, f, x, cy, it[1] as String, it[2] as Number, Graphics.TEXT_JUSTIFY_LEFT); }
            else if (it[0] == :m) { m(dc, f, x, cy, it[1] as String, it[2] as Number, Graphics.TEXT_JUSTIFY_LEFT); }
            else if (it[0] == :icon) { Icons.draw(dc, it[1] as Symbol, x, cy, it[2] as Number, it.size() > 3 ? it[3] : null); }
            ext[i] = [x, x + (widths[i] as Number)];
            x += (widths[i] as Number) + gap;
        }
        return ext;
    }

    function date(dc as Graphics.Dc, f as Fonts, cy as Number) as Void {
        var g = Gregorian.info(Time.now(), Time.FORMAT_MEDIUM);
        var str = (g.day_of_week as String).toUpper() + " " + (g.day as Number).toString() + " " + (g.month as String).toUpper();
        s(dc, f, 130, cy, str, C.WHITE, Graphics.TEXT_JUSTIFY_CENTER);
    }

    // Michroma hours, grey colon, minutes, then amber seconds on the same
    // baseline. Returns [secondsX, secondsTop] for partial updates.
    function time(dc as Graphics.Dc, f as Fonts, base as Number, is24 as Boolean) as Array {
        var ct = System.getClockTime();
        var hh = Fmt.hourString(ct.hour, is24);
        var mm = ct.min.format("%02d");
        var wH = dc.getTextWidthInPixels(hh, f.time);
        var wC = dc.getTextWidthInPixels(":", f.time);
        var wM = dc.getTextWidthInPixels(mm, f.time);
        var secW = dc.getTextWidthInPixels("00", f.m);
        var x = 130 - (wH + wC + wM + 5 + secW) / 2;
        var top = base - FM.T_BASE;
        dc.setColor(C.WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, top, f.time, hh, Graphics.TEXT_JUSTIFY_LEFT);
        dc.setColor(C.GREY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x + wH, top, f.time, ":", Graphics.TEXT_JUSTIFY_LEFT);
        dc.setColor(C.WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x + wH + wC, top, f.time, mm, Graphics.TEXT_JUSTIFY_LEFT);
        var sx = x + wH + wC + wM + 5;
        var sTop = base - FM.M_BASE;
        dc.setColor(C.AMBER, Graphics.COLOR_TRANSPARENT);
        dc.drawText(sx, sTop, f.m, ct.sec.format("%02d"), Graphics.TEXT_JUSTIFY_LEFT);
        return [sx, sTop, secW];
    }

    // Redraws only the seconds. Called every second in low-power mode.
    function partialSeconds(dc as Graphics.Dc, f as Fonts, box as Array?) as Void {
        if (box == null) { return; }
        var x = box[0] as Number;
        var top = box[1] as Number;
        var w = (box[2] as Number) + 4;
        dc.setClip(x - 2, top, w, FM.M_H);
        dc.setColor(C.BLACK, C.BLACK);
        dc.fillRectangle(x - 2, top, w, FM.M_H);
        dc.setColor(C.AMBER, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, top, f.m, System.getClockTime().sec.format("%02d"), Graphics.TEXT_JUSTIFY_LEFT);
        dc.clearClip();
    }

    // Progress ring: dark track, colored fill (a full circle once complete),
    // value in the middle, label below.
    function ring(dc as Graphics.Dc, f as Fonts, cx as Number, cy as Number, pct as Float, value as String, label as String,
                  arc as Number, valueColor as Number) as Void {
        var r = 24;
        dc.setPenWidth(2);
        dc.setColor(C.DARK, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, cy, r);
        if (pct > 0.0) {
            dc.setColor(arc, Graphics.COLOR_TRANSPARENT);
            if (pct >= 0.995) {
                dc.drawCircle(cx, cy, r);
            } else {
                var end = 90 - (360.0 * pct).toNumber();
                if (end < 0) { end += 360; }
                dc.drawArc(cx, cy, r, Graphics.ARC_CLOCKWISE, 90, end);
            }
        }
        dc.setPenWidth(1);
        m(dc, f, cx, cy, value, valueColor, Graphics.TEXT_JUSTIFY_CENTER);
        s(dc, f, cx, cy + 36, label, C.GREY, Graphics.TEXT_JUSTIFY_CENTER);
    }
}

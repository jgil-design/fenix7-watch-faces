import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;

// Small line icons sized for 8px capitals. x is the left edge, cy the center.
module Icons {
    function width(sym as Symbol) as Number {
        if (sym == :dot) { return 2; }
        if (sym == :sunset || sym == :sunrise) { return 13; }
        if (sym == :heart) { return 9; }
        if (sym == :drop) { return 7; }
        if (sym == :gauge || sym == :moon) { return 11; }
        if (sym == :trendUp || sym == :trendDown || sym == :trendFlat) { return 7; }
        if (sym == :wind) { return 13; }
        if (sym == :fish) { return 15; }
        return 13;
    }

    function draw(dc as Graphics.Dc, sym as Symbol, x as Number, cy as Number, color as Number, value) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.setPenWidth(1);
        if (sym == :dot) {
            dc.fillRectangle(x, cy - 1, 2, 2);
        } else if (sym == :sunset || sym == :sunrise) {
            dc.drawLine(x, cy + 4, x + 13, cy + 4);
            dc.drawArc(x + 6, cy + 4, 3, Graphics.ARC_COUNTER_CLOCKWISE, 0, 180);
            dc.drawLine(x + 6, cy - 4, x + 6, cy);
            if (sym == :sunset) {
                dc.drawLine(x + 4, cy - 2, x + 6, cy);
                dc.drawLine(x + 6, cy, x + 9, cy - 3);
            } else {
                dc.drawLine(x + 4, cy - 2, x + 6, cy - 4);
                dc.drawLine(x + 6, cy - 4, x + 9, cy - 1);
            }
        } else if (sym == :heart) {
            poly(dc, x, cy - 4, [[1, 0], [2, 0], [4, 2], [6, 0], [7, 0], [8, 1], [8, 3], [4, 7], [0, 3], [0, 1], [1, 0]]);
        } else if (sym == :drop) {
            poly(dc, x, cy, [[3, -4], [6, 1], [5, 3], [1, 3], [0, 1], [3, -4]]);
        } else if (sym == :gauge) {
            dc.drawArc(x + 5, cy + 3, 5, Graphics.ARC_COUNTER_CLOCKWISE, 0, 180);
            dc.drawLine(x + 5, cy + 3, x + 7, cy - 1);
        } else if (sym == :trendDown) {
            dc.fillPolygon([[x, cy - 2], [x + 7, cy - 2], [x + 3, cy + 2]]);
        } else if (sym == :trendUp) {
            dc.fillPolygon([[x, cy + 2], [x + 7, cy + 2], [x + 3, cy - 2]]);
        } else if (sym == :trendFlat) {
            dc.drawLine(x, cy, x + 7, cy);
        } else if (sym == :wind) {
            dc.drawLine(x, cy - 2, x + 8, cy - 2);
            dc.drawArc(x + 8, cy - 4, 2, Graphics.ARC_CLOCKWISE, 270, 0);
            dc.drawLine(x, cy + 1, x + 10, cy + 1);
            dc.drawArc(x + 10, cy + 3, 2, Graphics.ARC_CLOCKWISE, 0, 90);
        } else if (sym == :fish) {
            dc.drawEllipse(x + 5, cy, 5, 3);
            dc.drawLine(x + 10, cy, x + 14, cy - 3);
            dc.drawLine(x + 14, cy - 3, x + 14, cy + 3);
            dc.drawLine(x + 14, cy + 3, x + 10, cy);
            dc.drawPoint(x + 3, cy - 1);
        } else if (sym == :moon) {
            moon(dc, x + 5, cy, color, value);
        } else {
            weather(dc, sym, x, cy, color);
        }
    }

    // Moon disc lit by phase. value = [illuminated 0..1, waxing].
    function moon(dc as Graphics.Dc, xc as Number, cy as Number, color as Number, value) as Void {
        var k = 0.5;
        var waxing = true;
        if (value != null) {
            k = (value as Array)[0] as Float;
            waxing = (value as Array)[1] as Boolean;
        }
        dc.drawCircle(xc, cy, 5);
        for (var dy = -5; dy <= 5; dy++) {
            var w = Math.sqrt(25 - dy * dy);
            var t = w * (1.0 - 2.0 * k);
            var a;
            var b;
            if (waxing) { a = xc + t; b = xc + w; } else { a = xc - w; b = xc - t; }
            if (b - a >= 0.5) {
                dc.drawLine(a.toNumber(), cy + dy, b.toNumber() + 1, cy + dy);
            }
        }
    }

    function weather(dc as Graphics.Dc, sym as Symbol, x as Number, cy as Number, color as Number) as Void {
        if (sym == :clear) {
            dc.drawCircle(x + 6, cy, 3);
            dc.drawLine(x + 6, cy - 6, x + 6, cy - 4);
            dc.drawLine(x + 6, cy + 5, x + 6, cy + 7);
            dc.drawLine(x, cy, x + 2, cy);
            dc.drawLine(x + 10, cy, x + 12, cy);
            return;
        }
        if (sym == :partly) {
            dc.drawCircle(x + 4, cy - 3, 2);
        }
        dc.setColor(C.BLACK, C.BLACK);
        dc.fillRoundedRectangle(x + 3, cy - 2, 10, 7, 3);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawRoundedRectangle(x + 3, cy - 2, 10, 7, 3);
        if (sym == :rain) {
            dc.drawLine(x + 5, cy + 6, x + 4, cy + 8);
            dc.drawLine(x + 8, cy + 6, x + 7, cy + 8);
            dc.drawLine(x + 11, cy + 6, x + 10, cy + 8);
        } else if (sym == :snow) {
            dc.drawPoint(x + 5, cy + 7);
            dc.drawPoint(x + 8, cy + 7);
            dc.drawPoint(x + 11, cy + 7);
        } else if (sym == :storm) {
            dc.drawLine(x + 9, cy + 5, x + 7, cy + 8);
            dc.drawLine(x + 7, cy + 8, x + 9, cy + 8);
        }
    }

    function poly(dc as Graphics.Dc, ox as Number, oy as Number, pts as Array) as Void {
        for (var i = 1; i < pts.size(); i++) {
            var a = pts[i - 1] as Array;
            var b = pts[i] as Array;
            dc.drawLine(ox + (a[0] as Number), oy + (a[1] as Number), ox + (b[0] as Number), oy + (b[1] as Number));
        }
    }
}

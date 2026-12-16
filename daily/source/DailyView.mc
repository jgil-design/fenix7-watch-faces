import Toybox.ActivityMonitor;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

// Daily (v12): date, weather / next sun event / heart rate, Michroma clock with
// seconds, four rings (Body Battery, steps, active calories, battery days),
// and the day's high and low.
class DailyView extends WatchUi.WatchFace {
    private var _f;
    private var _secBox = null;
    private var _sun = null;
    private var _sunAt = 0;
    private var _regions = [];

    // Ring rules
    private const CAL_GOAL = 500;
    private const BB_LOW = 25;
    private const BB_HIGH = 80;
    private const BATT_GOOD_PCT = 50;
    private const BATT_LOW_DAYS = 3;

    // Layout (pixels on the 260px screen)
    private const Y_DATE = 32;
    private const Y_INFO = 52;
    private const Y_TIME_BASE = 105;
    private const Y_RINGS = 150;
    private const Y_HL = 219;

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

        // Weather, next sun event, heart rate
        if (now - _sunAt > 600) { _sun = Data.sunTimes(); _sunAt = now; }
        var cc = Data.conditions();
        var sunIcon = :sunset;
        var sunType = Hold.SUNSET;
        var sunStr = "--:--";
        if (_sun != null) {
            var rise = _sun[:rise] as Time.Moment;
            var set = _sun[:set] as Time.Moment;
            if (now < rise.value()) {
                sunIcon = :sunrise; sunType = Hold.SUNRISE; sunStr = Fmt.clock(rise, is24);
            } else if (now < set.value()) {
                sunStr = Fmt.clock(set, is24);
            } else if (_sun[:nextRise] != null) {
                sunIcon = :sunrise; sunType = Hold.SUNRISE; sunStr = Fmt.clock(_sun[:nextRise] as Time.Moment, is24);
            }
        }
        var hr = Data.heartRate();
        var hrStr = "--";
        if (hr != null) { hrStr = hr.toString(); }
        var ext = Draw.row(dc, f, 130, Y_INFO, [
            [:icon, Data.conditionIcon(cc != null ? cc.condition : null), C.GREY],
            [:s, Data.temp(cc != null ? cc.temperature : null) + "°", C.GREY],
            [:gap, 3], [:icon, :dot, C.GREY], [:gap, 3],
            [:icon, sunIcon, C.GREY],
            [:s, sunStr, C.GREY],
            [:gap, 3], [:icon, :dot, C.GREY], [:gap, 3],
            [:icon, :heart, C.GREY],
            [:s, hrStr, C.GREY]
        ], 4);
        var y0 = Y_INFO - 12;
        var y1 = Y_INFO + 12;
        regions.add([(ext[0] as Array)[0] - 8, y0, (ext[3] as Array)[0], y1, Hold.CURRENT_WEATHER]);
        regions.add([(ext[3] as Array)[1], y0, (ext[8] as Array)[0], y1, sunType]);
        regions.add([(ext[8] as Array)[1], y0, (ext[11] as Array)[1] + 8, y1, Hold.HEART_RATE]);

        _secBox = Draw.time(dc, f, Y_TIME_BASE, is24);

        // Body Battery: green over 80, amber 25-80, red under 25.
        var bb = Data.bodyBattery();
        if (bb == null) {
            Draw.ring(dc, f, 46, Y_RINGS, 0.0, "--", "BODY", C.AMBER, C.WHITE);
        } else {
            var arc = bb > BB_HIGH ? C.GREEN : (bb < BB_LOW ? C.RED : C.AMBER);
            Draw.ring(dc, f, 46, Y_RINGS, bb / 100.0, bb.toString(), "BODY", arc, bb < BB_LOW ? C.RED : C.WHITE);
        }

        // Steps: amber in progress, full green ring once the goal is reached.
        var am = ActivityMonitor.getInfo();
        var steps = (am.steps == null) ? 0 : am.steps as Number;
        var goal = (am.stepGoal == null || am.stepGoal == 0) ? 10000 : am.stepGoal as Number;
        var sp = steps.toFloat() / goal;
        Draw.ring(dc, f, 102, Y_RINGS, sp > 1.0 ? 1.0 : sp, Fmt.kilo(steps), "K STEPS", sp >= 1.0 ? C.GREEN : C.AMBER, C.WHITE);

        // Active calories toward 500.
        var cal = Data.activeCalories();
        if (cal == null) {
            Draw.ring(dc, f, 158, Y_RINGS, 0.0, "--", "K CAL", C.AMBER, C.WHITE);
        } else {
            var cp = cal.toFloat() / CAL_GOAL;
            Draw.ring(dc, f, 158, Y_RINGS, cp > 1.0 ? 1.0 : cp, Fmt.kilo(cal), "K CAL", cp >= 1.0 ? C.GREEN : C.AMBER, C.WHITE);
        }

        // Battery: fill shows charge; value is days left. Green over 50%,
        // amber with 3+ days left, red under 3 days.
        var pct = Data.battery();
        var days = Data.batteryDays();
        var daysStr = "--";
        if (days != null) { daysStr = days.toString(); }
        var low = days != null && days < BATT_LOW_DAYS;
        var barc = pct > BATT_GOOD_PCT ? C.GREEN : (low ? C.RED : C.AMBER);
        Draw.ring(dc, f, 214, Y_RINGS, pct / 100.0, daysStr, "D BATT", barc, low ? C.RED : C.WHITE);

        regions.add([18, Y_RINGS - 27, 74, Y_RINGS + 44, Hold.BODY_BATTERY]);
        regions.add([74, Y_RINGS - 27, 130, Y_RINGS + 44, Hold.STEPS]);
        regions.add([130, Y_RINGS - 27, 186, Y_RINGS + 44, Hold.CALORIES]);
        regions.add([186, Y_RINGS - 27, 242, Y_RINGS + 44, Hold.BATTERY]);

        // High and low
        Draw.row(dc, f, 130, Y_HL, [
            [:s, "H", C.AMBER],
            [:m, Data.temp(cc != null ? cc.highTemperature : null) + "°", C.WHITE],
            [:gap, 6],
            [:s, "L", C.AMBER],
            [:m, Data.temp(cc != null ? cc.lowTemperature : null) + "°", C.WHITE]
        ], 4);
        regions.add([60, Y_HL - 14, 200, Y_HL + 14, Hold.CURRENT_WEATHER]);

        _regions = regions;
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

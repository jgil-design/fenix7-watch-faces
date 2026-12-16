import Toybox.Activity;
import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.SensorHistory;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.UserProfile;
import Toybox.Weather;

// Every value either face shows. Anything the watch can't provide is null,
// and the views draw "--" in its place.
module Data {

    function statute() as Boolean {
        return System.getDeviceSettings().temperatureUnits == System.UNIT_STATUTE;
    }

    function is24() as Boolean {
        return System.getDeviceSettings().is24Hour;
    }

    // ---- Body ----

    function heartRate() as Number? {
        var info = Activity.getActivityInfo();
        if (info != null && info.currentHeartRate != null) {
            return info.currentHeartRate;
        }
        if ((Toybox has :SensorHistory) && (SensorHistory has :getHeartRateHistory)) {
            var s = SensorHistory.getHeartRateHistory({:period => 1}).next();
            if (s != null && s.data != null && (s.data as Number) < 255) {
                return (s.data as Number).toNumber();
            }
        }
        return null;
    }

    function bodyBattery() as Number? {
        if ((Toybox has :SensorHistory) && (SensorHistory has :getBodyBatteryHistory)) {
            var s = SensorHistory.getBodyBatteryHistory({:period => 1}).next();
            if (s != null && s.data != null) {
                return (s.data as Numeric).toNumber();
            }
        }
        return null;
    }

    // The watch only reports total calories, so active = total minus the
    // resting burn so far today. The resting rate is measured from the watch's
    // own numbers: between 3 and 5 AM almost all calories are resting, so
    // total / time-since-midnight is Garmin's resting rate. The lowest reading
    // each night is kept (a trip to the kitchen only raises it). Until the
    // first night, it falls back to a formula from the user profile.
    function activeCalories() as Number? {
        var info = ActivityMonitor.getInfo();
        if (info.calories == null) { return null; }
        var total = info.calories as Number;
        var now = Time.now().value();
        var el = now - Time.today().value();
        var rate = restingPerDay(total, el);
        if (rate == null) { return total; }
        var active = (total - (rate as Float) * el / 86400.0).toNumber();
        return active < 0 ? 0 : active;
    }

    function restingPerDay(total as Number, el as Number) as Float? {
        var g = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        var day = (g.year as Number) * 400 + (g.month as Number) * 32 + (g.day as Number);
        var stored = Application.Storage.getValue("restRate");
        if (el >= 3 * 3600 && el < 5 * 3600 && total > 0) {
            var r = total * 86400.0 / el;
            if (stored == null || (stored as Array)[0] != day || r < ((stored as Array)[1] as Float)) {
                stored = [day, r];
                Application.Storage.setValue("restRate", stored);
            }
        }
        if (stored != null) { return (stored as Array)[1] as Float; }
        var p = UserProfile.getProfile();
        if (p == null || p.weight == null || p.height == null || p.birthYear == null) { return null; }
        var kg = (p.weight as Number) / 1000.0;
        var cm = (p.height as Number).toFloat();
        var age = g.year - (p.birthYear as Number);
        var bmr = 10.0 * kg + 6.25 * cm - 5.0 * age;
        bmr += (p.gender == UserProfile.GENDER_FEMALE) ? -161.0 : 5.0;
        return bmr * 1.2;
    }

    // ---- Watch ----

    function battery() as Float {
        return System.getSystemStats().battery;
    }

    // Solar charge 0-100, 0 when the panel isn't charging, null without solar.
    function solar() as Number? {
        var st = System.getSystemStats();
        if (!(st has :solarIntensity) || st.solarIntensity == null) { return null; }
        var v = st.solarIntensity as Number;
        return v < 0 ? 0 : v;
    }

    // ---- Weather ----

    function conditions() as Weather.CurrentConditions? {
        if (!(Toybox has :Weather)) { return null; }
        return Weather.getCurrentConditions();
    }

    function temp(c as Numeric?) as String {
        if (c == null) { return "--"; }
        var v = c.toFloat();
        if (statute()) { v = v * 9.0 / 5.0 + 32.0; }
        return Math.round(v).toNumber().toString();
    }

    function wind(cc as Weather.CurrentConditions?) as String {
        if (cc == null || cc.windSpeed == null) { return "--"; }
        var mps = cc.windSpeed as Float;
        var speed = statute() ? mps * 2.23694 : mps * 3.6;
        var dir = (cc.windBearing == null) ? "" : Fmt.compass(cc.windBearing as Number);
        return (dir.length() > 0 ? dir + " " : "") + Math.round(speed).toNumber().toString();
    }

    function conditionIcon(cond as Number?) as Symbol {
        if (cond == null) { return :cloudy; }
        if (cond == Weather.CONDITION_CLEAR || cond == Weather.CONDITION_MOSTLY_CLEAR || cond == Weather.CONDITION_FAIR) { return :clear; }
        if (cond == Weather.CONDITION_PARTLY_CLOUDY || cond == Weather.CONDITION_PARTLY_CLEAR || cond == Weather.CONDITION_THIN_CLOUDS) { return :partly; }
        if (cond == Weather.CONDITION_THUNDERSTORMS || cond == Weather.CONDITION_SCATTERED_THUNDERSTORMS || cond == Weather.CONDITION_CHANCE_OF_THUNDERSTORMS) { return :storm; }
        if (cond == Weather.CONDITION_SNOW || cond == Weather.CONDITION_LIGHT_SNOW || cond == Weather.CONDITION_HEAVY_SNOW || cond == Weather.CONDITION_WINTRY_MIX || cond == Weather.CONDITION_FLURRIES || cond == Weather.CONDITION_SLEET) { return :snow; }
        if (cond == Weather.CONDITION_RAIN || cond == Weather.CONDITION_LIGHT_RAIN || cond == Weather.CONDITION_HEAVY_RAIN || cond == Weather.CONDITION_SHOWERS || cond == Weather.CONDITION_SCATTERED_SHOWERS || cond == Weather.CONDITION_CHANCE_OF_SHOWERS || cond == Weather.CONDITION_DRIZZLE || cond == Weather.CONDITION_LIGHT_SHOWERS) { return :rain; }
        return :cloudy;
    }

    function rain(cc as Weather.CurrentConditions?) as String {
        if (cc == null || cc.precipitationChance == null) { return "--"; }
        return (cc.precipitationChance as Number).toString() + "%";
    }

    // ---- Location and sun ----

    // Best known location: live position, else where the weather was observed,
    // else the last one saved. Saves whatever it finds for next time.
    function location() as Position.Location? {
        var loc = null;
        var info = Activity.getActivityInfo();
        if (info != null && info.currentLocation != null) {
            loc = info.currentLocation;
        } else {
            var cc = conditions();
            if (cc != null && cc.observationLocationPosition != null) {
                loc = cc.observationLocationPosition;
            }
        }
        if (loc != null) {
            var d = loc.toDegrees();
            if ((d[0] as Double).abs() > 0.01 || (d[1] as Double).abs() > 0.01) {
                Application.Storage.setValue("lat", d[0].toFloat());
                Application.Storage.setValue("lon", d[1].toFloat());
                return loc;
            }
        }
        var lat = Application.Storage.getValue("lat");
        var lon = Application.Storage.getValue("lon");
        if (lat == null || lon == null) { return null; }
        return new Position.Location({:latitude => lat, :longitude => lon, :format => :degrees});
    }

    // Today's sunrise and sunset plus tomorrow's sunrise, as Moments:
    // {:rise, :set, :nextRise}. Null without a location.
    function sunTimes() as Dictionary? {
        if (!((Toybox has :Weather) && (Weather has :getSunrise))) { return null; }
        var loc = location();
        if (loc == null) { return null; }
        var today = Time.today().add(new Time.Duration(43200));
        var tomorrow = today.add(new Time.Duration(86400));
        var rise = Weather.getSunrise(loc, today);
        var set = Weather.getSunset(loc, today);
        if (rise == null || set == null) { return null; }
        return {:rise => rise, :set => set, :nextRise => Weather.getSunrise(loc, tomorrow)};
    }

    // ---- Air and terrain ----

    // Sea-level pressure for display, plus its change over about 3 hours.
    // Returns [value, unitIsInHg, trend] with trend :trendUp/:trendDown/:trendFlat.
    function pressure() as Array? {
        var info = Activity.getActivityInfo();
        var pa = (info != null) ? info.meanSeaLevelPressure : null;
        var trend = :trendFlat;
        if ((Toybox has :SensorHistory) && (SensorHistory has :getPressureHistory)) {
            var it = SensorHistory.getPressureHistory({
                :period => new Time.Duration(3 * 3600),
                :order => SensorHistory.ORDER_OLDEST_FIRST
            });
            var first = it.next();
            var last = first;
            var s = first;
            while (s != null) {
                if (s.data != null) { last = s; }
                s = it.next();
            }
            if (first != null && last != null && first.data != null && last.data != null) {
                var delta = (last.data as Float) - (first.data as Float);
                if (delta > 100.0) { trend = :trendUp; }
                else if (delta < -100.0) { trend = :trendDown; }
                if (pa == null) { pa = last.data; }
            }
        }
        if (pa == null) { return null; }
        var p = (pa as Float);
        if (statute()) {
            return [(p * 0.0002953).format("%.2f"), true, trend];
        }
        return [(p / 100.0).toNumber().toString(), false, trend];
    }

    // Sea-level-equivalent pressure trend over 12 hours, as up to 24 averaged
    // points (oldest first) in Pa. Null when there is too little history.
    function pressureSeries() as Array? {
        if (!((Toybox has :SensorHistory) && (SensorHistory has :getPressureHistory))) { return null; }
        var it = SensorHistory.getPressureHistory({
            :period => new Time.Duration(12 * 3600),
            :order => SensorHistory.ORDER_NEWEST_FIRST
        });
        var now = Time.now().value();
        var start = now - 12 * 3600;
        var sums = new [24];
        var counts = new [24];
        var s = it.next();
        var seen = 0;
        // Capped: during activities the barometer logs far more often, and a
        // watch face that runs too long gets shut down.
        while (s != null && seen < 800) {
            seen++;
            if (s.data != null && s.when != null) {
                var idx = ((s.when.value() - start) * 24) / (12 * 3600);
                if (idx >= 0 && idx < 24) {
                    sums[idx] = (sums[idx] == null ? 0.0 : sums[idx]) + (s.data as Float);
                    counts[idx] = (counts[idx] == null ? 0 : counts[idx]) + 1;
                }
            }
            s = it.next();
        }
        var out = [];
        for (var i = 0; i < 24; i++) {
            if (counts[i] != null) { out.add((sums[i] as Float) / (counts[i] as Number)); }
        }
        return out.size() >= 2 ? out : null;
    }

    // Moon phase from the date: [illuminated 0..1, waxing, percent string].
    function moon() as Array {
        var days = (Time.now().value() - 947182440) / 86400.0;
        var cycle = 29.530588853;
        var age = days - (days / cycle).toNumber() * cycle;
        if (age < 0) { age += cycle; }
        var k = (1.0 - Math.cos(2.0 * Math.PI * age / cycle)) / 2.0;
        return [k, age < cycle / 2.0, Math.round(k * 100).toNumber().toString() + "%"];
    }

    function batteryDays() as Number? {
        var st = System.getSystemStats();
        if (!(st has :batteryInDays) || st.batteryInDays == null) { return null; }
        return (st.batteryInDays as Float).toNumber();
    }

    function elevation() as String {
        var info = Activity.getActivityInfo();
        var m = (info != null) ? info.altitude : null;
        if (m == null && (Toybox has :SensorHistory) && (SensorHistory has :getElevationHistory)) {
            var s = SensorHistory.getElevationHistory({:period => 1}).next();
            if (s != null) { m = s.data; }
        }
        if (m == null) { return "--"; }
        var v = (m as Float);
        if (System.getDeviceSettings().elevationUnits == System.UNIT_STATUTE) { v = v * 3.28084; }
        return Fmt.commas(Math.round(v).toNumber());
    }
}

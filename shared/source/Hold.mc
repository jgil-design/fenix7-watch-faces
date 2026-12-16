import Toybox.Lang;
import Toybox.WatchUi;

// Touch-and-hold on the face opens the matching Garmin widget.
module Hold {
    // Native widget types (Complications.Type values), kept as plain numbers so
    // the code still loads on devices older than Connect IQ 4.2.
    const BATTERY = 1;
    const STEPS = 2;
    const CALORIES = 3;
    const CURRENT_WEATHER = 8;
    const CALENDAR = 12;
    const SUNRISE = 13;
    const SUNSET = 14;
    const SEA_LEVEL_PRESSURE = 16;
    const HEART_RATE = 18;
    const BODY_BATTERY = 23;

    function open(type as Number) as Boolean {
        if (!(Toybox has :Complications)) { return false; }
        try {
            Toybox.Complications.exitTo(new Toybox.Complications.Id(type as Toybox.Complications.Type));
            return true;
        } catch (e) {
            return false;
        }
    }

    // regions: [[x0, y0, x1, y1, type], ...]. Returns the first match's type.
    function find(regions as Array, x as Number, y as Number) as Number? {
        for (var i = 0; i < regions.size(); i++) {
            var r = regions[i] as Array;
            if (x >= (r[0] as Number) && x <= (r[2] as Number) && y >= (r[1] as Number) && y <= (r[3] as Number)) {
                return r[4] as Number;
            }
        }
        return null;
    }
}

class HoldDelegate extends WatchUi.WatchFaceDelegate {
    private var _view;

    function initialize(view) {
        WatchFaceDelegate.initialize();
        _view = view;
    }

    function onPress(clickEvent as WatchUi.ClickEvent) as Boolean {
        var c = clickEvent.getCoordinates();
        var type = Hold.find(_view.regions(), c[0] as Number, c[1] as Number);
        if (type == null) { return false; }
        return Hold.open(type);
    }
}

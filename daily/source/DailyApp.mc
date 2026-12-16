import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class DailyApp extends Application.AppBase {
    function initialize() {
        AppBase.initialize();
    }

    function getInitialView() {
        var v = new DailyView();
        return [v, new HoldDelegate(v)];
    }
}

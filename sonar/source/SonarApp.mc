import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class SonarApp extends Application.AppBase {
    function initialize() {
        AppBase.initialize();
    }

    function getInitialView() {
        var v = new SonarView();
        return [v, new HoldDelegate(v)];
    }
}

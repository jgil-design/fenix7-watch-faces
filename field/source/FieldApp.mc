import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class FieldApp extends Application.AppBase {
    function initialize() {
        AppBase.initialize();
    }

    function getInitialView() {
        var v = new FieldView();
        return [v, new HoldDelegate(v)];
    }
}

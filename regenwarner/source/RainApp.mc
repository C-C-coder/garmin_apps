import Toybox.Application;
import Toybox.WatchUi;
import Toybox.Lang;

class RainApp extends Application.AppBase {
    function initialize() { AppBase.initialize(); }
    function getInitialView() {
        var view = new RainView();
        return [view, new RainDelegate(view)];
    }
}

class RainDelegate extends WatchUi.BehaviorDelegate {
    private var _view as RainView;
    function initialize(view as RainView) {
        BehaviorDelegate.initialize();
        _view = view;
    }
    // Start-Taste: sofort neu abfragen
    function onSelect() as Boolean {
        _view.refresh();
        return true;
    }
}

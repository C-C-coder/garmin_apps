import Toybox.Application;
import Toybox.WatchUi;
import Toybox.Lang;

class RainApp extends Application.AppBase {
    function initialize() { AppBase.initialize(); }
    function getInitialView() {
        var data = new RainData();
        var view = new RainView(data);
        return [view, new RainDelegate(view, data)];
    }
}

// HOCH/RUNTER (oder wischen): Seite wechseln
// START: neu laden, auf der Radarseite: Vorschau +15 min
// HOCH halten: Testmodus mit kuenstlicher Regenfront
class RainDelegate extends WatchUi.BehaviorDelegate {
    private var _view as RainView;
    private var _data as RainData;
    function initialize(view as RainView, data as RainData) {
        BehaviorDelegate.initialize();
        _view = view;
        _data = data;
    }
    function onNextPage() as Boolean { _view.turn(1); return true; }
    function onPreviousPage() as Boolean { _view.turn(-1); return true; }
    function onSelect() as Boolean {
        if (_view.page == 1) { _view.stepTime(); } else { _data.refresh(); }
        return true;
    }
    function onMenu() as Boolean { _data.toggleDemo(); return true; }
}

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
// HOCH halten: Menue (Karte, Testregen, Open-Meteo erzwingen)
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
    // Bildschirm antippen (Radar): 20 <-> 50 km
    function onTap(event as WatchUi.ClickEvent) as Boolean {
        if (_view.page != 1) { return false; }
        _view.toggleWide();
        return true;
    }
    function onMenu() as Boolean {
        var menu = new WatchUi.Menu2({ :title => "Regenwarner" });
        menu.addItem(new WatchUi.MenuItem("Karte", "Regen auf Karte", :map, {}));
        menu.addItem(new WatchUi.ToggleMenuItem("Testregen", null, :demo, _data.demo, {}));
        menu.addItem(new WatchUi.ToggleMenuItem("Open-Meteo", "Fallback testen", :model, _data.forceModel, {}));
        if (_view.page == 1) {
            menu.addItem(new WatchUi.ToggleMenuItem("Radius 50 km", null, :wide, _data.wide, {}));
        }
        WatchUi.pushView(menu, new RainMenuDelegate(_data), WatchUi.SLIDE_UP);
        return true;
    }
}

class RainMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _data as RainData;
    function initialize(data as RainData) {
        Menu2InputDelegate.initialize();
        _data = data;
    }
    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
        if (id == :wide) {
            _data.setWide(!_data.wide);
        } else if (id == :demo) {
            _data.toggleDemo();
        } else if (id == :model) {
            _data.toggleModel();
        } else if (_data.position() != null) {
            var map = new RainMap(_data);
            WatchUi.pushView(map, new RainMapDelegate(map), WatchUi.SLIDE_IMMEDIATE);
        }
    }
}

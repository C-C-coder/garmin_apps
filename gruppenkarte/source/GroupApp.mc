import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class GroupApp extends Application.AppBase {
    private var _g as Group?;

    function initialize() { AppBase.initialize(); }

    function onStart(state as Dictionary?) as Void {
        _g = new Group();
        _g.start();
    }

    function onStop(state as Dictionary?) as Void {
        if (_g != null) { _g.stop(); }
    }

    function onSettingsChanged() as Void {
        if (_g != null) { _g.sync(); }
    }

    function getInitialView() {
        var map = new GroupMap(_g);
        return [map, new MapDelegate(_g, map)];
    }
}

// HOCH/RUNTER: Zoom, START: Personen, HOCH halten: Menue
class MapDelegate extends WatchUi.BehaviorDelegate {
    private var _g as Group;
    private var _map as GroupMap;

    function initialize(g as Group, map as GroupMap) {
        BehaviorDelegate.initialize();
        _g = g;
        _map = map;
    }

    function onPreviousPage() as Boolean { _map.zoom(-1); return true; }
    function onNextPage() as Boolean { _map.zoom(1); return true; }

    function onSelect() as Boolean {
        var menu = new WatchUi.Menu2({ :title => "Personen" });
        for (var i = 0; i < _g.others.size(); i++) {
            var p = _g.others[i];
            var sub = (p.stale() ? "zuletzt " : "") + Geo.age(p.age());
            if (_g.lat != null) { sub = Geo.text(Geo.distance(_g.lat, _g.lon, p.lat, p.lon)) + ", " + sub; }
            menu.addItem(new WatchUi.MenuItem(p.name, sub, p.id, {}));
        }
        if (_g.others.size() == 0) {
            menu.addItem(new WatchUi.MenuItem("Noch niemand", _g.state, :none, {}));
        }
        menu.addItem(new WatchUi.MenuItem("Alle zeigen", null, :all, {}));
        WatchUi.pushView(menu, new PeopleDelegate(_g, _map), WatchUi.SLIDE_UP);
        return true;
    }

    function onMenu() as Boolean {
        var menu = new WatchUi.Menu2({ :title => "Gruppenkarte" });
        menu.addItem(new WatchUi.ToggleMenuItem("Testpersonen", "ohne Server", :test, _g.test, {}));
        menu.addItem(new WatchUi.MenuItem("Standort loeschen", "vom Server", :remove, {}));
        WatchUi.pushView(menu, new OptionsDelegate(_g), WatchUi.SLIDE_UP);
        return true;
    }
}

class PeopleDelegate extends WatchUi.Menu2InputDelegate {
    private var _g as Group;
    private var _map as GroupMap;

    function initialize(g as Group, map as GroupMap) {
        Menu2InputDelegate.initialize();
        _g = g;
        _map = map;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        if (id instanceof Lang.String) {
            var menu = new WatchUi.Menu2({ :title => item.getLabel() });
            menu.addItem(new WatchUi.MenuItem("Auf Karte", "Linie zur Person", :map, {}));
            menu.addItem(new WatchUi.MenuItem("Pfeil", "Richtung und Meter", :arrow, {}));
            WatchUi.pushView(menu, new ModeDelegate(_g, _map, id), WatchUi.SLIDE_LEFT);
            return;
        }
        if (id == :all) {
            _g.selected = null;
            _map.fit();
        }
        WatchUi.popView(WatchUi.SLIDE_DOWN);
    }
}

class ModeDelegate extends WatchUi.Menu2InputDelegate {
    private var _g as Group;
    private var _map as GroupMap;
    private var _id as String;

    function initialize(g as Group, map as GroupMap, id as String) {
        Menu2InputDelegate.initialize();
        _g = g;
        _map = map;
        _id = id;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        var arrow = item.getId() == :arrow;
        _g.selected = _id;
        _map.fit();
        // beide Menues schliessen
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
        if (arrow) {
            WatchUi.pushView(new ArrowView(_g, _id), new WatchUi.BehaviorDelegate(), WatchUi.SLIDE_IMMEDIATE);
        }
    }
}

class OptionsDelegate extends WatchUi.Menu2InputDelegate {
    private var _g as Group;

    function initialize(g as Group) {
        Menu2InputDelegate.initialize();
        _g = g;
    }

    function onSelect(item as WatchUi.MenuItem) as Void {
        if (item.getId() == :test) { _g.toggleTest(); } else { _g.remove(); }
        WatchUi.popView(WatchUi.SLIDE_DOWN);
    }
}

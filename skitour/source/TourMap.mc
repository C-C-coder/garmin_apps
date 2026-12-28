import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

// Ein Bildschirm: Garmin-Karte, eingefaerbte Haenge, Stufe, Neigung hier und oben
class TourMap extends WatchUi.MapView {
    private var _app as TourApp;
    private var _lat as Double = 47.3d;
    private var _lon as Double = 13.0d;
    private var _span as Float = 0.0;        // 0 = Ausschnitt noch nicht gesetzt
    private var _rects as Array = [];        // fertig berechnete Farbflaechen
    private var _key as String = "";
    private var _timer as Toybox.Timer.Timer = new Toybox.Timer.Timer();
    private var _busy as Boolean = false;    // Berechnung laeuft
    private var _work as Array = [];
    private var _jLat as Double = 0.0d;
    private var _jLon as Double = 0.0d;
    private var _jSpan as Float = 500.0;
    private var _row as Number = 0;
    private var _w as Number = 0;

    function initialize(app as TourApp) {
        MapView.initialize();
        _app = app;
        setMapMode(WatchUi.MAP_MODE_PREVIEW);
        var s = System.getDeviceSettings();
        setScreenVisibleArea(0, 0, s.screenWidth, s.screenHeight);
        center();
    }

    private function loc(lat, lon) as Position.Location {
        return new Position.Location({ :latitude => lat, :longitude => lon, :format => :degrees });
    }

    // quadratischer Ausschnitt um die eigene Position, Norden oben
    // Neu setzen nur ab 10 m Bewegung, sonst wird die Karte nie fertig gezeichnet
    function center() as Void {
        if (_app.data.lat != null) {
            if (_span == _app.span && _app.data.distance(_lat, _lon) < 10) { return; }
            _lat = _app.data.lat;
            _lon = _app.data.lon;
        }
        if (_span != _app.span) { _rects = []; }
        _span = _app.span;
        var half = _app.span / 2;
        var dLat = half / 111320.0;
        var dLon = half / (111320.0 * Math.cos(_lat * Math.PI / 180));
        setMapVisibleArea(loc(_lat + dLat, _lon - dLon), loc(_lat - dLat, _lon + dLon));
        // Garmin-Marker: muss genau unter dem weissen Punkt liegen (Kontrolle der Ueberlagerung)
        clear();
        setMapMarker(new WatchUi.MapMarker(loc(_lat, _lon)));
    }

    private function overlay(dc as Graphics.Dc) as Void {
        var d = _app.data;
        var key = _lat.format("%.5f") + _lon.format("%.5f") + _span + " " + d.ground.version + d.usable()
            + (d.report == null ? "" : d.report["n"] + d.report["ps"]);
        if (!_busy && !key.equals(_key)) {
            _key = key;
            _busy = true;
            _work = [];
            _row = 0;
            _w = dc.getWidth();
            _jLat = _lat;
            _jLon = _lon;
            _jSpan = _app.span;
            _timer.start(method(:step), 50, false);
        }
        var fills = [null, Graphics.createColor(70, 150, 120, 200), Graphics.createColor(110, 255, 140, 0), Graphics.createColor(130, 255, 0, 0)];
        for (var i = 0; i < _rects.size(); i++) {
            var q = _rects[i] as Array;
            dc.setFill(fills[q[0]]);
            dc.fillRectangle(q[1], q[2], q[3], q[4]);
        }
    }

    // Eine Zeile je Aufruf: alles auf einmal bricht die Uhr ab (IQ!)
    function step() as Void {
        var ppm = _w / _jSpan;
        var east = 111320.0 * Math.cos(_jLat * Math.PI / 180);
        var dLat = 0.02d / 64;
        var cw = dLat * east * ppm;
        var ch = dLat * 111320.0 * ppm;
        var half = _jSpan / 2;
        var row0 = Math.floor((_jLat - half / 111320.0) / dLat).toNumber();
        var col0 = Math.floor((_jLon - half / east) / dLat).toNumber();
        var rows = (_jSpan / (dLat * 111320.0)).toNumber() + 2;
        var cols = (_jSpan / (dLat * east)).toNumber() + 2;
        var ok = _app.data.usable();
        var lat = (row0 + _row + 0.5) * dLat;
        var y = _w / 2 - ((row0 + _row + 1) * dLat - _jLat) * 111320.0 * ppm;
        var start = 0;
        var last = 0;
        // gleiche Zellen einer Zeile als ein Rechteck zeichnen
        for (var c = 0; c <= cols; c++) {
            var v = 0;
            if (c < cols) { v = _app.data.rate(_app.data.ground.at(lat, (col0 + c + 0.5) * dLat), ok); }
            if (v != last) {
                if (last > 0) {
                    var x = _w / 2 + ((col0 + start) * dLat - _jLon) * east * ppm;
                    _work.add([last, x, y, (c - start) * cw + 1, ch + 1]);
                }
                start = c;
                last = v;
            }
        }
        _row++;
        if (_row < rows) {
            _timer.start(method(:step), 50, false);
            return;
        }
        _busy = false;
        if (_jSpan == _app.span) { _rects = _work; }
        WatchUi.requestUpdate();
    }

    private function box(dc as Graphics.Dc, y, str as String, color) as Void {
        var f = Graphics.FONT_XTINY;
        var bw = dc.getTextWidthInPixels(str, f) + 16;
        var bh = dc.getFontHeight(f);
        dc.setColor(color, color);
        dc.fillRoundedRectangle(dc.getWidth() / 2 - bw / 2, y - bh / 2, bw, bh, 8);
        dc.setColor(color == Graphics.COLOR_YELLOW || color == Graphics.COLOR_ORANGE ? Graphics.COLOR_BLACK : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(dc.getWidth() / 2, y, f, str, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    static function slope(c as Array?) as String {
        if (c == null) { return "--"; }
        return ["<25°", "25-30°", "30-35°", "35-40°", "40-45°", ">45°"][c[0]];
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        MapView.onUpdate(dc);
        var d = _app.data;
        var w = dc.getWidth();
        var h = dc.getHeight();
        if (d.lat != null) { overlay(dc); }
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(w / 2, h / 2, 11);
        dc.setColor(d.stale ? Graphics.COLOR_LT_GRAY : Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(w / 2, h / 2, 7);

        // oben: Gefahrenstufe und Zustand
        var head = d.state;
        var color = Graphics.COLOR_DK_GRAY;
        var r = d.report;
        if (r != null) {
            var max = 0;
            var lv = r["lv"] as Array;
            for (var i = 0; i < lv.size(); i++) {
                if (lv[i][0] > max) { max = lv[i][0]; }
            }
            head = "STUFE " + (max == 0 ? "-" : max.toString());
            color = [Graphics.COLOR_DK_GRAY, Graphics.COLOR_DK_GREEN, Graphics.COLOR_YELLOW, Graphics.COLOR_ORANGE, Graphics.COLOR_RED, Graphics.COLOR_RED][max];
            if (d.expired()) { head = "BERICHT ALT"; color = Graphics.COLOR_RED; }
            else if (d.elsewhere()) { head = "ANDERER ORT"; color = Graphics.COLOR_RED; }
            else if (d.offline) { head += " offline"; }
        }
        if (d.test) { head = "TEST " + head; }
        box(dc, h * 0.11, head, color);
        if (d.lat != null && d.ground.have < d.ground.want) {
            box(dc, h * 0.21, "Gelände " + d.ground.have + "/" + d.ground.want, Graphics.COLOR_DK_GRAY);
        }
        // Warnung
        if (d.stale) {
            box(dc, h * 0.31, "KEIN GPS", Graphics.COLOR_RED);
            box(dc, h * 0.41, "Letzter Standort " + d.fixTime(), Graphics.COLOR_DK_GRAY);
        }
        if (_app.alarm == 2) { box(dc, h * 0.31, "GEFAHRENHANG", Graphics.COLOR_RED); }
        else if (_app.alarm == 1) { box(dc, h * 0.31, "GEFAHR VON OBEN", Graphics.COLOR_ORANGE); }
        // unten: Neigung
        box(dc, h * 0.77, "HIER " + slope(_app.here), d.danger(_app.here) >= 2 ? Graphics.COLOR_RED : Graphics.COLOR_BLACK);
        box(dc, h * 0.87, "OBEN " + (_app.above == null && _app.here != null ? "<25°" : slope(_app.above)), _app.aboveDanger >= 2 ? Graphics.COLOR_RED : Graphics.COLOR_BLACK);
        if (_app.session != null) {
            dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(w * 0.075, h / 2, w * 0.018);
        }
    }
}

// HOCH/RUNTER: Infoseiten, START: Aufzeichnung, HOCH halten: Menü
class TourMapDelegate extends WatchUi.BehaviorDelegate {
    private var _app as TourApp;

    function initialize(app as TourApp) {
        BehaviorDelegate.initialize();
        _app = app;
    }

    private function info(page as Number) as Boolean {
        var view = new TourView(_app, page);
        WatchUi.pushView(view, new TourDelegate(_app, view), WatchUi.SLIDE_UP);
        return true;
    }

    function onNextPage() as Boolean { return info(0); }
    function onPreviousPage() as Boolean { return info(3); }
    function onSelect() as Boolean { _app.toggleRecording(); return true; }
    function onMenu() as Boolean {
        var menu = new WatchUi.Menu2({ :title => "TourCheck" });
        menu.addItem(new WatchUi.MenuItem("Zoom", _app.span.toNumber() + " m", :zoom, {}));
        menu.addItem(new WatchUi.MenuItem("Neu laden", null, :load, {}));
        menu.addItem(new WatchUi.ToggleMenuItem("Testort", "Hohe Tauern", :test, _app.data.test, {}));
        WatchUi.pushView(menu, new TourMenuDelegate(_app), WatchUi.SLIDE_UP);
        return true;
    }
    // während der Aufzeichnung nicht versehentlich beenden
    function onBack() as Boolean { return _app.session != null; }
}

class TourMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _app as TourApp;
    function initialize(app as TourApp) {
        Menu2InputDelegate.initialize();
        _app = app;
    }
    function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
        if (id == :zoom) {
            _app.span = _app.span == 500.0 ? 900.0 : 500.0;
            _app.map.center();
        } else if (id == :test) {
            _app.toggleTest();
        } else {
            _app.data.refresh();
        }
        WatchUi.requestUpdate();
    }
}

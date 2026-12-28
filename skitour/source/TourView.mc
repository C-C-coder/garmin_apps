import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.WatchUi;

class TourView extends WatchUi.View {
    var page as Number = 0;
    private var _app as TourApp;

    function initialize(app as TourApp) {
        View.initialize();
        _app = app;
    }

    function turn(step as Number) as Void {
        page = (page + step + 5) % 5;
        WatchUi.requestUpdate();
    }

    private function text(dc as Graphics.Dc, x, y, font, str as String, color) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, font, str, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    private function levelColor(level as String) {
        if (level.equals("1")) { return Graphics.COLOR_GREEN; }
        if (level.equals("2")) { return Graphics.COLOR_YELLOW; }
        if (level.equals("3")) { return Graphics.COLOR_ORANGE; }
        if (level.equals("4") || level.equals("5")) { return Graphics.COLOR_RED; }
        return Graphics.COLOR_DK_GRAY;
    }

    // Position: in der Demo ohne GPS der Start der Demo-Tour
    private function here() as Array? {
        var d = _app.data;
        if (d.demo && d.valid) { return [d.track[0][0], d.track[0][1]]; }
        if (_app.lat != null) { return [_app.lat, _app.lon]; }
        return null;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var d = _app.data;
        var w = dc.getWidth();
        var h = dc.getHeight();
        var c = w / 2;
        if (page == 4) {
            emergency(dc, c, h);
        } else if (!d.valid) {
            text(dc, c, h * 0.42, Graphics.FONT_SMALL, "Code ungueltig", Graphics.COLOR_ORANGE);
            text(dc, c, h * 0.56, Graphics.FONT_XTINY, "neu kopieren", Graphics.COLOR_WHITE);
        } else if (page == 0) {
            overview(dc, c, w, h);
        } else if (page == 1) {
            nextSpot(dc, c, w, h);
        } else if (page == 2) {
            profile(dc, c, w, h);
        } else {
            checklist(dc, c, h);
        }
        for (var i = 0; i < 5; i++) {
            dc.setColor(i == page ? Graphics.COLOR_WHITE : Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(c + (i - 2) * w * 0.04, h * 0.95, w * 0.01);
        }
        if (d.demo && page != 4) { text(dc, c, h * 0.08, Graphics.FONT_XTINY, "DEMO", Graphics.COLOR_RED); }
        if (_app.session != null) {
            dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(w * 0.08, h / 2, w * 0.018);
        }
    }

    private function overview(dc, c, w, h) as Void {
        var d = _app.data;
        var missing = d.flags.find("L") != null;
        dc.setPenWidth((w * 0.035).toNumber());
        dc.setColor(missing ? Graphics.COLOR_RED : levelColor(d.level), Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(c, h / 2, w / 2 - (w * 0.018).toNumber());
        dc.setPenWidth(1);
        text(dc, c, h * 0.17, Graphics.FONT_XTINY, d.start.substring(8, 10) + "." + d.start.substring(5, 7) + ".  " + d.start.substring(11, 16), Graphics.COLOR_LT_GRAY);
        if (missing) {
            text(dc, c, h * 0.30, Graphics.FONT_SMALL, "BERICHT FEHLT", Graphics.COLOR_RED);
            text(dc, c, h * 0.40, Graphics.FONT_XTINY, "nicht geprueft!", Graphics.COLOR_RED);
        } else {
            text(dc, c, h * 0.27, Graphics.FONT_XTINY, "LAWINENSTUFE", Graphics.COLOR_LT_GRAY);
            text(dc, c, h * 0.40, Graphics.FONT_NUMBER_MEDIUM, d.level, levelColor(d.level));
        }
        var y = h * 0.54;
        for (var i = 0; i < d.problems.length() && i < 3; i++) {
            var p = d.problems.substring(i, i + 1);
            if (!p.equals("-")) {
                text(dc, c, y, Graphics.FONT_XTINY, TourData.name(p), Graphics.COLOR_WHITE);
                y += h * 0.08;
            }
        }
        if (d.flags.find("W") != null) {
            text(dc, c, h * 0.78, Graphics.FONT_XTINY, "ohne Wetterdaten", Graphics.COLOR_RED);
        } else if (d.flags.find("M") != null) {
            text(dc, c, h * 0.78, Graphics.FONT_XTINY, "nicht alle Stellen!", Graphics.COLOR_RED);
        }
        text(dc, c, h * 0.86, Graphics.FONT_XTINY, "Sonne bis " + d.sunset, Graphics.COLOR_YELLOW);
    }

    private function nextSpot(dc, c, w, h) as Void {
        var d = _app.data;
        var pos = here();
        var best = null;
        var dist = null;
        if (pos != null) {
            for (var i = 0; i < d.spots.size(); i++) {
                var v = TourData.vector(pos[0], pos[1], d.spots[i][0], d.spots[i][1]);
                if (dist == null || v[0] < dist[0]) {
                    dist = v;
                    best = d.spots[i];
                }
            }
        }
        if (best == null) {
            text(dc, c, h * 0.44, Graphics.FONT_SMALL, d.spots.size() == 0 ? "Keine Treffer" : "suche GPS", Graphics.COLOR_ORANGE);
            text(dc, c, h * 0.58, Graphics.FONT_XTINY, "keine Entwarnung", Graphics.COLOR_WHITE);
            return;
        }
        var color = best[2] == 2 ? Graphics.COLOR_RED : Graphics.COLOR_ORANGE;
        text(dc, c, h * 0.18, Graphics.FONT_XTINY, "NAECHSTE STELLE", Graphics.COLOR_LT_GRAY);
        text(dc, c, h * 0.29, Graphics.FONT_SMALL, TourData.name(best[3]), color);
        // Pfeil relativ zur Bewegungsrichtung
        var a = dist[1] * Math.PI / 180 - _app.heading;
        var shape = [[0.0, -0.14], [0.09, 0.10], [0.0, 0.05], [-0.09, 0.10]];
        var pts = [];
        for (var i = 0; i < shape.size(); i++) {
            var x = shape[i][0] * w;
            var y = shape[i][1] * w;
            pts.add([c + x * Math.cos(a) - y * Math.sin(a), h * 0.51 + x * Math.sin(a) + y * Math.cos(a)]);
        }
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.fillPolygon(pts);
        var m = dist[0].toNumber();
        text(dc, c, h * 0.73, Graphics.FONT_MEDIUM, m >= 1000 ? (m / 1000.0).format("%.1f") + " km" : m + " m", Graphics.COLOR_WHITE);
        var dirs = ["N", "NO", "O", "SO", "S", "SW", "W", "NW"];
        text(dc, c, h * 0.84, Graphics.FONT_XTINY, "Richtung " + dirs[((dist[1] + 22.5) / 45).toNumber() % 8], Graphics.COLOR_LT_GRAY);
    }

    private function profile(dc, c, w, h) as Void {
        var d = _app.data;
        var t = d.track;
        var lo = t[0][2];
        var hi = t[0][2];
        for (var i = 1; i < t.size(); i++) {
            if (t[i][2] < lo) { lo = t[i][2]; }
            if (t[i][2] > hi) { hi = t[i][2]; }
        }
        var left = w * 0.14;
        var width = w * 0.72;
        var base = h * 0.68;
        var scale = h * 0.34 / (hi > lo ? hi - lo : 1);
        text(dc, c, h * 0.18, Graphics.FONT_XTINY, "HOEHENPROFIL", Graphics.COLOR_LT_GRAY);
        text(dc, c, h * 0.27, Graphics.FONT_XTINY, lo + " - " + hi + " m", Graphics.COLOR_WHITE);
        var step = width / (t.size() - 1);
        for (var i = 0; i < t.size() - 1; i++) {
            var x = left + i * step;
            dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon([[x, base], [x, base - (t[i][2] - lo) * scale], [x + step + 1, base - (t[i + 1][2] - lo) * scale], [x + step + 1, base]]);
        }
        // Gefahrenstellen am naechsten Trackpunkt einzeichnen
        for (var k = 0; k < d.spots.size(); k++) {
            var near = 0;
            var best = null;
            for (var i = 0; i < t.size(); i++) {
                var m = TourData.vector(d.spots[k][0], d.spots[k][1], t[i][0], t[i][1])[0];
                if (best == null || m < best) {
                    best = m;
                    near = i;
                }
            }
            dc.setColor(d.spots[k][2] == 2 ? Graphics.COLOR_RED : Graphics.COLOR_ORANGE, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(left + near * step, base - (t[near][2] - lo) * scale, w * 0.022);
        }
        text(dc, c, h * 0.78, Graphics.FONT_XTINY, d.spots.size() + " markierte Stellen", Graphics.COLOR_WHITE);
        text(dc, c, h * 0.86, Graphics.FONT_XTINY, "Menue: Karte", Graphics.COLOR_LT_GRAY);
    }

    private function checklist(dc, c, h) as Void {
        var rows = ["LVS an + Gruppencheck", "Schaufel und Sonde", "Erste Hilfe, Biwaksack", "Handy geladen", "Umkehrzeit vereinbart"];
        text(dc, c, h * 0.18, Graphics.FONT_XTINY, "VOR DEM START", Graphics.COLOR_LT_GRAY);
        for (var i = 0; i < rows.size(); i++) {
            text(dc, c, h * (0.32 + i * 0.11), Graphics.FONT_XTINY, rows[i], Graphics.COLOR_WHITE);
        }
    }

    private function emergency(dc, c, h) as Void {
        text(dc, c, h * 0.20, Graphics.FONT_MEDIUM, "NOTRUF 112", Graphics.COLOR_RED);
        text(dc, c, h * 0.34, Graphics.FONT_XTINY, "Bergrettung AT 140", Graphics.COLOR_WHITE);
        text(dc, c, h * 0.43, Graphics.FONT_XTINY, "CH 1414   IT 118", Graphics.COLOR_WHITE);
        // hier nie die Demo-Position zeigen
        if (_app.lat != null) {
            text(dc, c, h * 0.60, Graphics.FONT_SMALL, _app.lat.format("%.5f"), Graphics.COLOR_WHITE);
            text(dc, c, h * 0.72, Graphics.FONT_SMALL, _app.lon.format("%.5f"), Graphics.COLOR_WHITE);
        } else {
            text(dc, c, h * 0.66, Graphics.FONT_SMALL, "suche GPS", Graphics.COLOR_ORANGE);
        }
    }
}

class TourMap extends WatchUi.MapView {
    function initialize(data as TourData) {
        MapView.initialize();
        setMapMode(WatchUi.MAP_MODE_PREVIEW);
        var line = new WatchUi.MapPolyline();
        line.setColor(Graphics.COLOR_BLUE);
        line.setWidth(4);
        var n = data.track[0][0], s = n, e = data.track[0][1], w = e;
        for (var i = 0; i < data.track.size(); i++) {
            var p = data.track[i];
            line.addLocation(loc(p[0], p[1]));
            if (p[0] > n) { n = p[0]; }
            if (p[0] < s) { s = p[0]; }
            if (p[1] > e) { e = p[1]; }
            if (p[1] < w) { w = p[1]; }
        }
        setPolyline(line);
        var markers = [] as Array<WatchUi.MapMarker>;
        for (var i = 0; i < data.spots.size(); i++) {
            markers.add(new WatchUi.MapMarker(loc(data.spots[i][0], data.spots[i][1])));
        }
        setMapMarker(markers);
        setMapVisibleArea(loc(n + 0.003, w - 0.004), loc(s - 0.003, e + 0.004));
        var set = System.getDeviceSettings();
        setScreenVisibleArea(0, 0, set.screenWidth, set.screenHeight);
    }

    private function loc(lat, lon) as Position.Location {
        return new Position.Location({ :latitude => lat, :longitude => lon, :format => :degrees });
    }
}

// HOCH/RUNTER: Seite, START: Aufzeichnung, HOCH halten: Karte
class TourDelegate extends WatchUi.BehaviorDelegate {
    private var _app as TourApp;
    private var _view as TourView;

    function initialize(app as TourApp, view as TourView) {
        BehaviorDelegate.initialize();
        _app = app;
        _view = view;
    }

    function onNextPage() as Boolean { _view.turn(1); return true; }
    function onPreviousPage() as Boolean { _view.turn(-1); return true; }
    function onSelect() as Boolean { _app.toggleRecording(); return true; }
    function onMenu() as Boolean {
        var menu = new WatchUi.Menu2({ :title => "TourCheck" });
        menu.addItem(new WatchUi.MenuItem("Karte", "Track und Stellen", :map, {}));
        menu.addItem(new WatchUi.ToggleMenuItem("Demo-Tour", null, :demo, _app.data.demo, {}));
        WatchUi.pushView(menu, new TourMenuDelegate(_app), WatchUi.SLIDE_UP);
        return true;
    }
    // waehrend der Aufzeichnung nicht versehentlich beenden
    function onBack() as Boolean { return _app.session != null; }
}

class TourMapDelegate extends WatchUi.BehaviorDelegate {
    function initialize() { BehaviorDelegate.initialize(); }
    function onBack() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
        return true;
    }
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
        if (id == :demo) {
            _app.toggleDemo();
        } else if (_app.data.valid) {
            WatchUi.pushView(new TourMap(_app.data), new TourMapDelegate(), WatchUi.SLIDE_IMMEDIATE);
        }
    }
}

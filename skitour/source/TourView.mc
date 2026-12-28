import Toybox.Graphics;
import Toybox.Lang;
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
        page = (page + step + 3) % 3;
        WatchUi.requestUpdate();
    }

    private function lines(dc as Graphics.Dc, rows as Array) as Void {
        var h = dc.getFontHeight(Graphics.FONT_XTINY) + 4;
        var y = (dc.getHeight() - h * rows.size()) / 2;
        for (var i = 0; i < rows.size(); i++) {
            dc.setColor(rows[i][1], Graphics.COLOR_TRANSPARENT);
            dc.drawText(dc.getWidth() / 2, y + i * h, Graphics.FONT_XTINY, rows[i][0], Graphics.TEXT_JUSTIFY_CENTER);
        }
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var d = _app.data;
        var w = Graphics.COLOR_WHITE;
        var red = Graphics.COLOR_RED;
        var orange = Graphics.COLOR_ORANGE;
        var rows = [];
        if (page == 2) {
            rows = [["NOTRUF 112", red], ["AT 140   CH 1414", w]];
            if (_app.lat != null) {
                rows.add([_app.lat.format("%.5f"), w]);
                rows.add([_app.lon.format("%.5f"), w]);
            } else {
                rows.add(["suche GPS", orange]);
            }
        } else if (!d.valid) {
            rows = [["Keine Tour geladen", orange], ["Code am Handy in den", w], ["App-Einstellungen", w], ["einfuegen", w]];
        } else if (page == 0) {
            rows = [["Start " + d.start.substring(8, 10) + "." + d.start.substring(5, 7) + ". " + d.start.substring(11, 16), w]];
            if (d.flags.find("L") != null) {
                rows.add(["BERICHT FEHLT", red]);
                rows.add(["nicht geprueft!", red]);
            } else {
                rows.add(["Gefahrenstufe " + d.level, orange]);
            }
            for (var i = 0; i < d.problems.length(); i++) {
                var p = d.problems.substring(i, i + 1);
                if (!p.equals("-")) { rows.add([TourData.name(p), w]); }
            }
            if (d.flags.find("W") != null) { rows.add(["ohne Wetterdaten", red]); }
            if (d.flags.find("M") != null) { rows.add(["nicht alle Stellen!", red]); }
            rows.add([_app.session == null ? "START = aufzeichnen" : "Aufzeichnung laeuft", w]);
        } else {
            var best = null;
            var dist = null;
            if (_app.lat != null) {
                for (var i = 0; i < d.spots.size(); i++) {
                    var v = TourData.vector(_app.lat, _app.lon, d.spots[i][0], d.spots[i][1]);
                    if (dist == null || v[0] < dist[0]) {
                        dist = v;
                        best = d.spots[i];
                    }
                }
            }
            if (best == null) {
                rows = [[d.spots.size() == 0 ? "Keine Treffer" : "suche GPS", orange], ["keine Entwarnung", w]];
            } else {
                var dirs = ["N", "NO", "O", "SO", "S", "SW", "W", "NW"];
                var m = dist[0].toNumber();
                rows = [["Naechste Stelle", w], [TourData.name(best[3]), best[2] == 2 ? red : orange],
                    [m >= 1000 ? (m / 1000.0).format("%.1f") + " km" : m + " m", w],
                    ["Richtung " + dirs[((dist[1] + 22.5) / 45).toNumber() % 8], w]];
            }
        }
        lines(dc, rows);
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
        if (_app.data.valid) { WatchUi.pushView(new TourMap(_app.data), new TourMapDelegate(), WatchUi.SLIDE_IMMEDIATE); }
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

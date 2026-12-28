import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.WatchUi;

// Seiten: Übersicht, je Lawinenproblem eine Windrose, Bericht, Checkliste, Notruf
class TourView extends WatchUi.View {
    var page as Number = 0;
    private var _app as TourApp;

    function initialize(app as TourApp) {
        View.initialize();
        _app = app;
    }

    private function problems() as Array {
        var r = _app.data.report;
        return r == null ? [] : r["pr"] as Array;
    }

    function pages() as Number { return problems().size() + 4; }

    function onReportPage() as Boolean { return page == problems().size() + 1; }

    function turn(step as Number) as Void {
        page = (page + step + pages()) % pages();
        WatchUi.requestUpdate();
    }

    private function text(dc as Graphics.Dc, x, y, font, str as String, color) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, font, str, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    private function levelColor(level as Number) {
        if (level == 1) { return Graphics.COLOR_GREEN; }
        if (level == 2) { return Graphics.COLOR_YELLOW; }
        if (level == 3) { return Graphics.COLOR_ORANGE; }
        if (level >= 4) { return Graphics.COLOR_RED; }
        return Graphics.COLOR_DK_GRAY;
    }

    // Warnzeile, wenn der gezeigte Bericht nicht (sicher) gilt
    private function warning() as String? {
        var d = _app.data;
        if (d.demo) { return "DEMO"; }
        if (d.expired()) { return "ABGELAUFEN"; }
        if (d.elsewhere()) { return "ANDERER ORT"; }
        if (d.offline) { return "OFFLINE"; }
        return null;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var w = dc.getWidth();
        var h = dc.getHeight();
        var c = w / 2;
        var r = _app.data.report;
        var n = problems().size();
        if (page >= pages()) { page = 0; }
        if (page == n + 3) {
            emergency(dc, c, h);
        } else if (page == n + 2) {
            checklist(dc, c, h);
        } else if (r == null) {
            text(dc, c, h * 0.44, Graphics.FONT_SMALL, _app.data.state, Graphics.COLOR_ORANGE);
            text(dc, c, h * 0.58, Graphics.FONT_XTINY, "keine Entwarnung", Graphics.COLOR_WHITE);
        } else if (page == 0) {
            overview(dc, r, c, w, h);
        } else if (page <= n) {
            rose(dc, problems()[page - 1] as Array, c, w, h);
        } else {
            reportCard(dc, r, c, h);
        }
        var count = pages();
        for (var i = 0; i < count; i++) {
            dc.setColor(i == page ? Graphics.COLOR_WHITE : Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(c + (i - (count - 1) / 2.0) * w * 0.035, h * 0.94, w * 0.009);
        }
        var warn = warning();
        if (warn != null && r != null && page <= n + 1) { text(dc, c, h * 0.08, Graphics.FONT_XTINY, warn, Graphics.COLOR_RED); }
        if (_app.session != null) {
            dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(w * 0.075, h / 2, w * 0.016);
        }
    }

    private function overview(dc, r as Dictionary, c, w, h) as Void {
        var lv = r["lv"] as Array;
        var max = 0;
        for (var i = 0; i < lv.size(); i++) {
            if (lv[i][0] > max) { max = lv[i][0]; }
        }
        dc.setPenWidth((w * 0.03).toNumber());
        dc.setColor(levelColor(max), Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(c, h / 2, w / 2 - (w * 0.016).toNumber());
        dc.setPenWidth(1);
        text(dc, c, h * 0.18, Graphics.FONT_XTINY, r["n"] as String, Graphics.COLOR_LT_GRAY);
        text(dc, c, h * 0.38, Graphics.FONT_NUMBER_MEDIUM, max == 0 ? "-" : max.toString(), levelColor(max));
        var y = h * 0.55;
        if (lv.size() > 1) {
            for (var i = 0; i < lv.size() && i < 3; i++) {
                text(dc, c, y, Graphics.FONT_XTINY, lv[i][0] + "  " + TourData.band(lv[i][1], lv[i][2]), Graphics.COLOR_WHITE);
                y += h * 0.08;
            }
        } else {
            text(dc, c, y, Graphics.FONT_XTINY, "Lawinengefahr", Graphics.COLOR_WHITE);
        }
        if (_app.altitude != null) {
            text(dc, c, h * 0.76, Graphics.FONT_XTINY, "du: " + _app.altitude.toNumber() + " m", Graphics.COLOR_LT_GRAY);
        }
        text(dc, c, h * 0.85, Graphics.FONT_XTINY, "Stand " + r["ps"], Graphics.COLOR_LT_GRAY);
    }

    // Ringsegment je Hangrichtung: rot = laut Bericht betroffen. Bewusst kein Pfeil.
    private function rose(dc, p as Array, c, w, h) as Void {
        var aspects = p[1] as String;
        var cy = h * 0.56;
        for (var s = 0; s < 8; s++) {
            var pts = [];
            for (var k = 0; k <= 3; k++) {
                var a = (s * 45 - 21 + k * 14) * Math.PI / 180;
                pts.add([c + 0.26 * w * Math.sin(a), cy - 0.26 * w * Math.cos(a)]);
            }
            for (var k = 3; k >= 0; k--) {
                var a = (s * 45 - 21 + k * 14) * Math.PI / 180;
                pts.add([c + 0.17 * w * Math.sin(a), cy - 0.17 * w * Math.cos(a)]);
            }
            var hit = aspects.substring(s, s + 1).equals("1");
            dc.setColor(hit ? Graphics.COLOR_RED : Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon(pts);
        }
        text(dc, c, h * 0.15, Graphics.FONT_SMALL, TourData.name(p[0]), Graphics.COLOR_WHITE);
        text(dc, c, cy - 0.31 * w, Graphics.FONT_XTINY, "N", Graphics.COLOR_LT_GRAY);
        text(dc, c + 0.31 * w, cy, Graphics.FONT_XTINY, "O", Graphics.COLOR_LT_GRAY);
        text(dc, c, cy + 0.31 * w, Graphics.FONT_XTINY, "S", Graphics.COLOR_LT_GRAY);
        text(dc, c - 0.31 * w, cy, Graphics.FONT_XTINY, "W", Graphics.COLOR_LT_GRAY);
        var lo = p[2] as Number;
        var hi = p[3] as Number;
        var label = TourData.band(lo, hi);
        var cut = label.find(" ");
        if (cut != null) {
            text(dc, c, cy - h * 0.045, Graphics.FONT_XTINY, label.substring(0, cut), Graphics.COLOR_WHITE);
            text(dc, c, cy + h * 0.045, Graphics.FONT_XTINY, label.substring(cut + 1, label.length()), Graphics.COLOR_WHITE);
        } else {
            text(dc, c, cy, Graphics.FONT_XTINY, label, Graphics.COLOR_WHITE);
        }
    }

    private function reportCard(dc, r as Dictionary, c, h) as Void {
        text(dc, c, h * 0.19, Graphics.FONT_SMALL, "Lagebericht", Graphics.COLOR_WHITE);
        text(dc, c, h * 0.33, Graphics.FONT_XTINY, r["n"] as String, Graphics.COLOR_LT_GRAY);
        text(dc, c, h * 0.45, Graphics.FONT_XTINY, "vom " + r["ps"], Graphics.COLOR_WHITE);
        text(dc, c, h * 0.55, Graphics.FONT_XTINY, "gültig bis", Graphics.COLOR_LT_GRAY);
        text(dc, c, h * 0.63, Graphics.FONT_XTINY, r["ts"] as String, _app.data.expired() ? Graphics.COLOR_RED : Graphics.COLOR_WHITE);
        text(dc, c, h * 0.80, Graphics.FONT_XTINY, "START = lesen", Graphics.COLOR_YELLOW);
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
        if (_app.data.lat != null) {
            text(dc, c, h * 0.60, Graphics.FONT_SMALL, _app.data.lat.format("%.5f"), Graphics.COLOR_WHITE);
            text(dc, c, h * 0.72, Graphics.FONT_SMALL, _app.data.lon.format("%.5f"), Graphics.COLOR_WHITE);
        } else {
            text(dc, c, h * 0.66, Graphics.FONT_SMALL, "suche GPS", Graphics.COLOR_ORANGE);
        }
    }
}

// Ganzer Bericht zum Blättern. Zeilen werden erst beim Anzeigen umbrochen.
class TourReader extends WatchUi.View {
    private var _paras as Array = [];
    private var _lines as Array = [];
    private var _next as Number = 0;
    private var _rest as String? = null;
    private var _first as Number = 0;
    private const ROWS = 7;

    function initialize(r as Dictionary) {
        View.initialize();
        var s = "Stand " + r["ps"] + "\ngültig bis " + r["ts"] + "\n" + r["n"] + "\n\n" + r["tx"];
        var i = s.find("\n");
        while (i != null) {
            _paras.add(s.substring(0, i));
            s = s.substring(i + 1, s.length());
            i = s.find("\n");
        }
        _paras.add(s);
    }

    private function fill(dc as Graphics.Dc, upto as Number) as Void {
        var max = dc.getWidth() * 0.76;
        while (_lines.size() < upto) {
            if (_rest == null) {
                if (_next >= _paras.size()) { return; }
                _rest = _paras[_next];
                _next++;
            }
            var s = _rest;
            // längstes Stück, das in die Zeile passt, an Leerzeichen getrennt
            var chars = s.toCharArray();
            var end = chars.size() > 45 ? 45 : chars.size();
            while (end > 1 && dc.getTextWidthInPixels(s.substring(0, end), Graphics.FONT_XTINY) > max) { end--; }
            var cut = end;
            if (end < chars.size()) {
                while (cut > 0 && chars[cut] != ' ') { cut--; }
                if (cut == 0) { cut = end; }
            }
            _lines.add(s.substring(0, cut));
            if (cut < chars.size() && chars[cut] == ' ') { cut++; }
            _rest = cut < chars.size() ? s.substring(cut, chars.size()) : null;
        }
    }

    function turn(step as Number) as Void {
        var to = _first + step * (ROWS - 1);
        if (to >= 0 && to < _lines.size()) { _first = to; }
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        fill(dc, _first + ROWS + 1);
        var h = dc.getHeight();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < ROWS && _first + i < _lines.size(); i++) {
            dc.drawText(dc.getWidth() / 2, h * (0.17 + i * 0.1), Graphics.FONT_XTINY, _lines[_first + i],
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        }
        dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
        dc.drawText(dc.getWidth() / 2, h * 0.90, Graphics.FONT_XTINY, _first + ROWS < _lines.size() ? "weiter" : "Ende",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}

class TourReaderDelegate extends WatchUi.BehaviorDelegate {
    private var _reader as TourReader;
    function initialize(reader as TourReader) {
        BehaviorDelegate.initialize();
        _reader = reader;
    }
    function onNextPage() as Boolean { _reader.turn(1); return true; }
    function onPreviousPage() as Boolean { _reader.turn(-1); return true; }
    function onBack() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
        return true;
    }
}

// HOCH/RUNTER: Seite, START: Aufzeichnung bzw. Bericht lesen, HOCH halten: Menü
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
    function onSelect() as Boolean {
        var r = _app.data.report;
        if (r != null && _view.onReportPage()) {
            var reader = new TourReader(r);
            WatchUi.pushView(reader, new TourReaderDelegate(reader), WatchUi.SLIDE_LEFT);
        } else {
            _app.toggleRecording();
        }
        return true;
    }
    function onMenu() as Boolean {
        var menu = new WatchUi.Menu2({ :title => "TourCheck" });
        menu.addItem(new WatchUi.MenuItem("Neu laden", null, :load, {}));
        menu.addItem(new WatchUi.ToggleMenuItem("Demo", null, :demo, _app.data.demo, {}));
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
        if (id == :demo) {
            _app.data.toggleDemo();
        } else {
            _app.data.refresh();
        }
        WatchUi.requestUpdate();
    }
}

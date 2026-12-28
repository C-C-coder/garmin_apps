import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.WatchUi;

// Infoseiten: alle Gefahren auf einen Blick, Bericht, Checkliste, Notruf
class TourView extends WatchUi.View {
    var page as Number;
    private var _app as TourApp;

    function initialize(app as TourApp, first as Number) {
        View.initialize();
        _app = app;
        page = first;
    }

    function onReportPage() as Boolean { return page == 1; }

    function turn(step as Number) as Void {
        page = (page + step + 4) % 4;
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

    function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var w = dc.getWidth();
        var h = dc.getHeight();
        var c = w / 2;
        var r = _app.data.report;
        if (page == 3) {
            emergency(dc, c, h);
        } else if (page == 2) {
            checklist(dc, c, h);
        } else if (r == null) {
            text(dc, c, h * 0.44, Graphics.FONT_SMALL, _app.data.state, Graphics.COLOR_ORANGE);
            text(dc, c, h * 0.58, Graphics.FONT_XTINY, "keine Entwarnung", Graphics.COLOR_WHITE);
        } else if (page == 0) {
            dangers(dc, r, c, w, h);
        } else {
            reportCard(dc, r, c, h);
        }
        for (var i = 0; i < 4; i++) {
            dc.setColor(i == page ? Graphics.COLOR_WHITE : Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(c + (i - 1.5) * w * 0.035, h * 0.94, w * 0.009);
        }
    }

    // Stufe und alle Probleme mit kleiner Windrose auf einer Seite
    private function dangers(dc, r as Dictionary, c, w, h) as Void {
        var lv = r["lv"] as Array;
        var head = "";
        var max = 0;
        for (var i = 0; i < lv.size(); i++) {
            if (lv[i][0] > max) { max = lv[i][0]; }
        }
        head = "Stufe " + (max == 0 ? "-" : max.toString());
        text(dc, c, h * 0.11, Graphics.FONT_SMALL, head, levelColor(max));
        if (lv.size() > 1) {
            head = lv[0][0] + " " + TourData.band(lv[0][1], lv[0][2]) + ", " + lv[1][0] + " " + TourData.band(lv[1][1], lv[1][2]);
            text(dc, c, h * 0.21, Graphics.FONT_XTINY, head, Graphics.COLOR_LT_GRAY);
        }
        var pr = r["pr"] as Array;
        var n = pr.size() > 3 ? 3 : pr.size();
        if (n == 0) { text(dc, c, h * 0.5, Graphics.FONT_XTINY, "kein Problem genannt", Graphics.COLOR_WHITE); }
        for (var i = 0; i < n; i++) {
            var p = pr[i] as Array;
            var y = h * (0.55 + (i - (n - 1) / 2.0) * 0.21);
            rose(dc, p[1] as String, w * 0.25, y, w);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.drawText(w * 0.39, y - h * 0.04, Graphics.FONT_XTINY, TourData.name(p[0]), Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
            dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.drawText(w * 0.39, y + h * 0.035, Graphics.FONT_XTINY, TourData.band(p[2], p[3]), Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        }
        text(dc, c, h * 0.875, Graphics.FONT_XTINY, "Stand " + r["ps"], _app.data.expired() ? Graphics.COLOR_RED : Graphics.COLOR_LT_GRAY);
    }

    // rot = Hangrichtung laut Bericht betroffen, oben ist Norden
    private function rose(dc, aspects as String, cx, cy, w) as Void {
        for (var s = 0; s < 8; s++) {
            var pts = [[cx, cy]];
            for (var k = 0; k <= 2; k++) {
                var a = (s * 45 - 20 + k * 20) * Math.PI / 180;
                pts.add([cx + 0.085 * w * Math.sin(a), cy - 0.085 * w * Math.cos(a)]);
            }
            dc.setColor(aspects.substring(s, s + 1).equals("1") ? Graphics.COLOR_RED : Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon(pts);
        }
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx, cy, 0.035 * w);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, cy, Graphics.FONT_XTINY, "N", Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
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
            if (_app.data.stale) {
                text(dc, c, h * 0.84, Graphics.FONT_XTINY, "ALT, von " + _app.data.fixTime(), Graphics.COLOR_ORANGE);
            }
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
        }
        return true;
    }
    function onBack() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_DOWN);
        return true;
    }
}

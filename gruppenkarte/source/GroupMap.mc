import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.WatchUi;

// Karte mit allen Personen, Norden oben
class GroupMap extends WatchUi.MapView {
    const SPANS = [100.0, 200.0, 500.0, 1000.0, 2000.0, 5000.0, 10000.0, 20000.0, 50000.0];
    const COLORS = [0xFF5500, 0x0055FF, 0xAA00FF, 0x00AA00, 0xFF0055];

    private var _g as Group;
    private var _zoom as Number = -1;        // -1 = alle (bzw. du und Ziel) im Bild
    private var _lat as Double = 47.8d;      // gesetzter Ausschnitt
    private var _lon as Double = 16.0d;
    private var _span as Float = 0.0;

    function initialize(g as Group) {
        MapView.initialize();
        _g = g;
        setMapMode(WatchUi.MAP_MODE_PREVIEW);
        var s = System.getDeviceSettings();
        setScreenVisibleArea(0, 0, s.screenWidth, s.screenHeight);
    }

    function onShow() as Void {
        MapView.onShow();
        _span = 0.0;
    }

    private function loc(lat as Double, lon as Double) as Position.Location {
        return new Position.Location({ :latitude => lat, :longitude => lon, :format => :degrees });
    }

    // Mittelpunkt und Breite in Metern, die gezeigt werden sollen
    private function wanted() as Array? {
        if (_g.lat == null) { return null; }
        var lat = _g.lat as Double;
        var lon = _g.lon as Double;
        var target = _g.person(_g.selected);
        if (_zoom >= 0) { return [lat, lon, SPANS[_zoom]]; }
        var list = target != null ? [target] : _g.others;
        // du bleibst in der Mitte, die weiteste Person passt noch aufs runde Display
        var far = 0.0d;
        for (var i = 0; i < list.size(); i++) {
            var d = Geo.distance(lat, lon, list[i].lat, list[i].lon);
            if (d > far) { far = d; }
        }
        var span = far * 2.8;
        if (span < 200) { span = 200.0d; }
        return [lat, lon, span.toFloat()];
    }

    // Neu setzen nur bei spuerbarer Aenderung, sonst wird die Karte nie fertig gezeichnet
    private function frame() as Void {
        var w = wanted();
        if (w == null) { return; }
        var span = w[2] as Float;
        if (_span > 0 && (span - _span).abs() < _span * 0.15 && Geo.distance(_lat, _lon, w[0], w[1]) < _span * 0.04) { return; }
        _lat = w[0];
        _lon = w[1];
        _span = span;
        var dLat = span / 2 / Geo.M;
        var dLon = span / 2 / (Geo.M * Math.cos(_lat * Math.PI / 180));
        setMapVisibleArea(loc(_lat + dLat, _lon - dLon), loc(_lat - dLat, _lon + dLon));
    }

    // step: -1 naeher, +1 weiter weg
    function zoom(step as Number) as Void {
        if (_zoom < 0) {
            var i = 0;
            while (i < SPANS.size() - 1 && SPANS[i] < _span) { i++; }
            _zoom = step < 0 ? i - 1 : i;
        } else {
            _zoom += step;
        }
        if (_zoom < 0) { _zoom = 0; }
        if (_zoom >= SPANS.size()) { _zoom = SPANS.size() - 1; }
        _span = 0.0;
        WatchUi.requestUpdate();
    }

    function fit() as Void {
        _zoom = -1;
        _span = 0.0;
        WatchUi.requestUpdate();
    }

    private function point(dc as Graphics.Dc, lat as Double, lon as Double) as Array<Number> {
        var o = Geo.offset(_lat, _lon, lat, lon);
        var ppm = dc.getWidth() / _span;
        return [(dc.getWidth() / 2 + o[0] * ppm).toNumber(), (dc.getHeight() / 2 - o[1] * ppm).toNumber()];
    }

    private function label(dc as Graphics.Dc, x as Number, y as Number, str as String, color as Number) as Void {
        var f = Graphics.FONT_XTINY;
        var w = dc.getTextWidthInPixels(str, f) + 14;
        var h = dc.getFontHeight(f);
        dc.setColor(color, color);
        dc.fillRoundedRectangle(x - w / 2, y - h / 2, w, h, 8);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, f, str, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        frame();
        MapView.onUpdate(dc);
        var w = dc.getWidth();
        var h = dc.getHeight();
        var target = _g.person(_g.selected);
        if (_g.lat != null && _span > 0) {
            var own = point(dc, _g.lat, _g.lon);
            if (target != null) {
                var t = point(dc, target.lat, target.lon);
                dc.setPenWidth(5);
                dc.setColor(Graphics.COLOR_RED, Graphics.COLOR_TRANSPARENT);
                dc.drawLine(own[0], own[1], t[0], t[1]);
                dc.setPenWidth(1);
            }
            for (var i = 0; i < _g.others.size(); i++) {
                var p = _g.others[i];
                var xy = point(dc, p.lat, p.lon);
                var color = p.stale() ? Graphics.COLOR_DK_GRAY : COLORS[i % COLORS.size()];
                dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
                dc.fillCircle(xy[0], xy[1], 11);
                dc.setColor(color, Graphics.COLOR_TRANSPARENT);
                dc.fillCircle(xy[0], xy[1], 8);
                label(dc, xy[0], xy[1] - 30, p.stale() ? p.name + " (alt)" : p.name, color);
            }
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(own[0], own[1], 11);
            dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(own[0], own[1], 7);
        }
        label(dc, w / 2, (h * 0.10).toNumber(), _g.state, Graphics.COLOR_DK_GRAY);
        if (target != null && _g.lat != null) {
            label(dc, w / 2, (h * 0.80).toNumber(), target.name + " " + Geo.text(Geo.distance(_g.lat, _g.lon, target.lat, target.lon)), Graphics.COLOR_BLACK);
            label(dc, w / 2, (h * 0.89).toNumber(), (target.stale() ? "Letzte Pos. " : "") + Geo.age(target.age()), target.stale() ? Graphics.COLOR_DK_RED : Graphics.COLOR_BLACK);
        } else if (_span > 0) {
            label(dc, w / 2, (h * 0.89).toNumber(), Geo.text(_span.toDouble()), Graphics.COLOR_BLACK);
        }
    }
}

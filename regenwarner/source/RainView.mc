import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Sensor;
import Toybox.Time;
import Toybox.WatchUi;

const PAGES = 3;
const COMPASS = ["N", "NNO", "NO", "ONO", "O", "OSO", "SO", "SSO",
                 "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"];

class RainView extends WatchUi.View {
    var page as Number = 0;
    private var _step as Number = 0;   // Radar: Intervalle in der Zukunft
    private var _data as RainData;
    private var _heading as Float = 0.0;   // Grad, 0 = Norden
    private var _compass as Boolean = false;

    function initialize(data as RainData) {
        View.initialize();
        _data = data;
    }

    function onShow() as Void {
        setCompass(page == 1);
        _data.start();
    }
    function onHide() as Void {
        setCompass(false);
        _data.stop();
    }

    // Kompass nur auf der Radarseite, spart Akku
    private function setCompass(on as Boolean) as Void {
        if (on == _compass) { return; }
        _compass = on;
        Sensor.enableSensorEvents(on ? method(:onSensor) : null);
    }

    function onSensor(info as Sensor.Info) as Void {
        if (info.heading != null) {
            _heading = (info.heading * 180 / Math.PI).toFloat();
        }
        WatchUi.requestUpdate();
    }

    function turn(by as Number) as Void {
        page = (page + by + PAGES) % PAGES;
        _step = 0;
        _data.setWide(false);
        setCompass(page == 1);
        WatchUi.requestUpdate();
    }

    function toggleWide() as Void {
        _data.setWide(!_data.wide);
        WatchUi.requestUpdate();
    }

    function stepTime() as Void {
        _step++;
        if (_data.firstSlot() + _step >= _data.times.size()) { _step = 0; }
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        if (page == 0) {
            drawForecast(dc);
        } else if (page == 1) {
            drawRadar(dc);
        } else {
            drawWeather(dc);
        }
        drawDots(dc);
    }

    private function text(dc as Graphics.Dc, y, font, s as String, color) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(dc.getWidth() / 2, y, font, s,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    // groesste Schrift, die an dieser Stelle noch ins runde Display passt
    private function fit(dc as Graphics.Dc, y, s as String, color) as Void {
        var h = dc.getHeight();
        var off = (y - h / 2.0).abs() + h * 0.04;
        var room = 2 * Math.sqrt(h * h / 4.0 - off * off) * 0.94;
        var font = Graphics.FONT_MEDIUM;
        if (dc.getTextWidthInPixels(s, font) > room) { font = Graphics.FONT_SMALL; }
        if (dc.getTextWidthInPixels(s, font) > room) { font = Graphics.FONT_XTINY; }
        text(dc, y, font, s, color);
    }

    private function drawDots(dc as Graphics.Dc) as Void {
        for (var i = 0; i < PAGES; i++) {
            dc.setColor(i == page ? Graphics.COLOR_WHITE : Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(dc.getWidth() * 0.04, dc.getHeight() / 2 + (i - 1) * 18, 5);
        }
    }

    // Seite 1: wann kommt Regen
    private function drawForecast(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var first = _data.firstSlot();
        if (_data.center.size() <= first) {
            var msg = _data.status.equals("") ? "Lade Daten..." : _data.status;
            fit(dc, h / 2, msg, Graphics.COLOR_WHITE);
            return;
        }
        var m = _data.minutesUntilRain();
        var front = _data.front();
        if (m == null && front != null) { m = front[:min] as Number; }
        if (m != null) {
            var now = _data.minutesUntilRain() == 0;
            var when = now ? "jetzt" : (m == 0 ? "in Kürze" : "in ~" + m + " min");
            fit(dc, h * 0.14, _data.rainName(front), Graphics.COLOR_WHITE);
            fit(dc, h * 0.25, when, Graphics.COLOR_WHITE);
            var dry = _data.dryText();
            if (dry != null) {
                fit(dc, h * 0.35, dry, Graphics.COLOR_GREEN);
            } else if (front != null) {
                text(dc, h * 0.35, Graphics.FONT_XTINY, "Front aus " + COMPASS[front[:dir]], Graphics.COLOR_YELLOW);
            }
        } else {
            text(dc, h * 0.16, Graphics.FONT_MEDIUM, "Trocken", Graphics.COLOR_WHITE);
            if (_data.grid.size() == 0) {
                text(dc, h * 0.28, Graphics.FONT_XTINY, "Lade Umgebung...", Graphics.COLOR_LT_GRAY);
            } else {
                var near = _data.nearestRain();
                var info = near == null ? "20 km Umkreis trocken"
                    : (_data.kindAt(Time.now().value()) == 1 ? "Schnee " : "Regen ") + near[:km] + " km " + COMPASS[near[:dir]];
                text(dc, h * 0.28, Graphics.FONT_XTINY, info, Graphics.COLOR_LT_GRAY);
            }
        }

        var warn = _data.warning();
        if (warn != null) {
            var level = warn[:level];
            var color = level >= 3 ? 0xFF0000 : (level == 2 ? 0xFF8800 : 0xFFFF00);
            fit(dc, h * 0.43, warn[:text] as String, color);
        }

        var left = w * 0.14;
        var step = w * 0.72 / SLOTS;
        var base = h * 0.66;
        var maxH = h * (warn == null ? 0.23 : 0.17);
        for (var i = first; i < _data.center.size() && i - first < SLOTS; i++) {
            var v = _data.center[i];
            if (v < WET) { continue; }
            var bar = v / 2.0 * maxH;
            if (bar > maxH) { bar = maxH; }
            if (bar < 3) { bar = 3; }
            dc.setColor(rainColor(v), Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(left + (i - first) * step, base - bar, step - 2, bar);
        }
        dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(left, base, left + SLOTS * step, base);
        dc.drawText(left, base, Graphics.FONT_XTINY, "jetzt", Graphics.TEXT_JUSTIFY_LEFT);
        dc.drawText(left + SLOTS * step, base, Graphics.FONT_XTINY, "+3h", Graphics.TEXT_JUSTIFY_RIGHT);
        var foot = _data.status.equals("") ? "Stand " + _data.updated : _data.status;
        text(dc, h * 0.80, Graphics.FONT_XTINY, foot, Graphics.COLOR_LT_GRAY);
        text(dc, h * 0.89, Graphics.FONT_XTINY, _data.source, Graphics.COLOR_LT_GRAY);
    }

    private function rainColor(v) {
        if (v < 0.2) { return 0x55FFFF; }
        if (v < 1.0) { return 0x0055FF; }
        if (v < 2.5) { return 0xFFFF00; }
        return 0xFF0000;
    }

    // Seite 2: Radar, dreht mit dem Kompass, Radius 20 oder 50 km
    private function drawRadar(dc as Graphics.Dc) as Void {
        var cx = dc.getWidth() / 2;
        var cy = dc.getHeight() / 2;
        var wide = _data.wide;
        var ppk = (cx * 0.92) / (wide ? 55.0 : 22.5);   // Pixel je km
        var slot = _data.firstSlot() + _step;
        if (_data.cells.size() == 0 || slot >= _data.times.size()) {
            var msg = _data.status.equals("") ? "Lade Radar..." : _data.status;
            text(dc, cy, Graphics.FONT_XTINY, msg, Graphics.COLOR_WHITE);
            return;
        }
        var rings = wide ? R_KM.size() : 7;
        for (var r = 0; r < rings; r++) {
            var out = (!wide && r == 6) ? 22.5 : R_OUT[r];
            var radius = (R_IN[r] + out) / 2 * ppk;
            var half = 180.0 / R_DIRS[r] + 0.5;
            dc.setPenWidth(((out - R_IN[r]) * ppk).toNumber() + 1);
            for (var d = 0; d < R_DIRS[r]; d++) {
                var vals = _data.cells[r][d] as Array?;
                if (vals == null || slot >= vals.size() || vals[slot] < WET) { continue; }
                var mid = 90.0 - d * 360.0 / R_DIRS[r] + _heading + 720.0;
                dc.setColor(rainColor(vals[slot]), Graphics.COLOR_TRANSPARENT);
                dc.drawArc(cx, cy, radius, Graphics.ARC_CLOCKWISE,
                    (mid + half).toNumber() % 360, (mid - half).toNumber() % 360);
            }
        }
        if (slot < _data.center.size() && _data.center[slot] >= WET) {
            dc.setColor(rainColor(_data.center[slot]), Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(cx, cy, 1.25 * ppk + 1);
        }
        var outer = (wide ? 50 : 20) * ppk;
        dc.setPenWidth(1);
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, cy, (wide ? 20 : 10) * ppk);
        dc.drawCircle(cx, cy, outer);
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx, cy, 5);
        // Norden-Marke wandert mit, Dreieck oben = Blickrichtung
        var north = -_heading * Math.PI / 180;
        dc.drawText(cx + outer * Math.sin(north), cy - outer * Math.cos(north), Graphics.FONT_XTINY, "N",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.fillPolygon([[cx, cy - 18], [cx - 8, cy - 6], [cx + 8, cy - 6]]);

        var min = (_data.times[slot] - 900 - Time.now().value()) / 60;
        var label = _step == 0 ? "jetzt" : "+" + min + "'";
        label += wide ? ", 50 km" : ", 20 km";
        if (_data.loading()) { label += " ..."; }
        text(dc, cy + cy * 0.45, Graphics.FONT_XTINY, label, Graphics.COLOR_WHITE);
        if (!_data.source.equals("GeoSphere")) {
            text(dc, cy + cy * 0.66, Graphics.FONT_XTINY, _data.source, Graphics.COLOR_YELLOW);
        }
    }

    // Seite 3: weitere Daten am Standort
    private function drawWeather(dc as Graphics.Dc) as Void {
        var h = dc.getHeight();
        var x = _data.extra;
        if (x == null) {
            text(dc, h / 2, Graphics.FONT_XTINY, "Lade Wetterdaten...", Graphics.COLOR_WHITE);
            return;
        }
        var wind = x[:ff] == null ? null : x[:ff] * 3.6;
        var gust = x[:fx] == null ? null : x[:fx] * 3.6;
        var from = x[:dd] == null ? "" : " " + COMPASS[((x[:dd] + 11.25) / 22.5).toNumber() % DIRS];
        var vis = x[:vis];
        var visText = vis == null ? "--" : (vis < 1000 ? vis.format("%.0f") + " m" : (vis / 1000.0).format("%.0f") + " km");

        text(dc, h * 0.13, Graphics.FONT_SMALL, fmt(x[:t]) + "°C", Graphics.COLOR_WHITE);
        text(dc, h * 0.23, Graphics.FONT_XTINY, "gefühlt " + fmt(feels(x[:t], x[:rh], wind)) + "°C", Graphics.COLOR_LT_GRAY);
        text(dc, h * 0.33, Graphics.FONT_XTINY, "Wind " + fmt(wind) + " km/h" + (from.equals("") ? "" : " aus" + from), Graphics.COLOR_WHITE);
        text(dc, h * 0.42, Graphics.FONT_XTINY, "Böen " + fmt(gust) + " km/h", Graphics.COLOR_WHITE);
        text(dc, h * 0.51, Graphics.FONT_XTINY, "Regenrisiko " + fmt(x[:prob]) + " %", Graphics.COLOR_WHITE);
        text(dc, h * 0.60, Graphics.FONT_XTINY, "Sicht " + visText, Graphics.COLOR_WHITE);
        var t = x[:thunder];
        var storm = t == null ? "Gewitter: --" : (t < 0 ? "Gewitter: nein (3h)" : "Gewitter in " + t + "'");
        text(dc, h * 0.70, Graphics.FONT_XTINY, storm,
            t != null && t >= 0 ? Graphics.COLOR_RED : Graphics.COLOR_LT_GRAY);
        if (x[:src] == null) {
            text(dc, h * 0.80, Graphics.FONT_XTINY, "GeoSphere", Graphics.COLOR_DK_GRAY);
            text(dc, h * 0.88, Graphics.FONT_XTINY, "Open-Meteo", Graphics.COLOR_DK_GRAY);
        } else {
            text(dc, h * 0.84, Graphics.FONT_XTINY, x[:src], Graphics.COLOR_DK_GRAY);
        }
    }

    private function fmt(v) as String {
        return v == null ? "--" : v.format("%.0f");
    }

    // kalt: Windchill wie in der Wetter-App, warm: mit Luftfeuchte (Steadman)
    private function feels(t, rh, wind) {
        if (t == null || wind == null) { return null; }
        if (t <= 10 && wind >= 4.8) {
            var p = Math.pow(wind, 0.16);
            return 13.12 + 0.6215 * t - 11.37 * p + 0.3965 * t * p;
        }
        if (t >= 20 && rh != null) {
            var e = rh / 100.0 * 6.105 * Math.pow(Math.E, 17.27 * t / (237.7 + t));
            return t + 0.33 * e - 0.7 * wind / 3.6 - 4.0;
        }
        return t;
    }
}

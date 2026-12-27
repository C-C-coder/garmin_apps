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

    function onShow() as Void { _data.start(); }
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
        setCompass(page == 1);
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
            text(dc, h / 2, Graphics.FONT_SMALL, _data.status, Graphics.COLOR_WHITE);
            return;
        }
        var m = _data.minutesUntilRain();
        var front = _data.front();
        var head = "Trocken";
        if (m != null) {
            head = m == 0 ? "Regen jetzt" : "Regen in " + m + "'";
        } else if (front != null) {
            head = "Front in " + front[:min] + "'";
        }
        text(dc, h * 0.15, Graphics.FONT_MEDIUM, head, Graphics.COLOR_WHITE);

        if (front != null) {
            text(dc, h * 0.26, Graphics.FONT_XTINY,
                "Front aus " + COMPASS[front[:dir]] + ", ~" + front[:speed] + " km/h", Graphics.COLOR_YELLOW);
        } else if (_data.grid.size() > 0) {
            var near = _data.nearestRain();
            var info = near == null ? "20 km Umkreis trocken"
                : "Regen " + near[:km] + " km " + COMPASS[near[:dir]];
            text(dc, h * 0.26, Graphics.FONT_XTINY, info, Graphics.COLOR_LT_GRAY);
        }

        var left = w * 0.14;
        var step = w * 0.72 / SLOTS;
        var base = h * 0.66;
        var maxH = h * 0.30;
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

    // Seite 2: Radar, dreht mit dem Kompass (oben = Blickrichtung), Radius 20 km
    private function drawRadar(dc as Graphics.Dc) as Void {
        var cx = dc.getWidth() / 2;
        var cy = dc.getHeight() / 2;
        var unit = (cx * 0.90) / (RINGS + 0.5);   // Pixel je Ring (5 km)
        var slot = _data.firstSlot() + _step;
        if (_data.grid.size() < RINGS || slot >= _data.times.size()) {
            var msg = _data.status.equals("") ? "Radar nur mit GeoSphere" : _data.status;
            text(dc, cy, Graphics.FONT_XTINY, msg, Graphics.COLOR_WHITE);
            return;
        }
        dc.setPenWidth(unit.toNumber() + 1);
        for (var r = 0; r < RINGS; r++) {
            for (var d = 0; d < DIRS; d++) {
                var vals = _data.grid[r][d] as Array;
                if (slot >= vals.size() || vals[slot] < WET) { continue; }
                var mid = 90.0 - d * 360.0 / DIRS + _heading + 720.0;
                dc.setColor(rainColor(vals[slot]), Graphics.COLOR_TRANSPARENT);
                dc.drawArc(cx, cy, (r + 1) * unit, Graphics.ARC_CLOCKWISE,
                    (mid + 12).toNumber() % 360, (mid - 12).toNumber() % 360);
            }
        }
        if (slot < _data.center.size() && _data.center[slot] >= WET) {
            dc.setColor(rainColor(_data.center[slot]), Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(cx, cy, unit * 0.5);
        }
        dc.setPenWidth(1);
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, cy, 2 * unit);   // 10 km
        dc.drawCircle(cx, cy, 4 * unit);   // 20 km
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(cx, cy, 5);
        // Norden-Marke wandert mit, Dreieck oben = Blickrichtung
        var north = -_heading * Math.PI / 180;
        dc.drawText(cx + 4 * unit * Math.sin(north), cy - 4 * unit * Math.cos(north), Graphics.FONT_XTINY, "N",
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.fillPolygon([[cx, cy - 18], [cx - 8, cy - 6], [cx + 8, cy - 6]]);

        var min = (_data.times[slot] - 900 - Time.now().value()) / 60;
        var label = _step == 0 ? "jetzt" : "+" + min + "'";
        if (_data.demo) { label = "TEST " + label; }
        text(dc, cy + 2 * unit, Graphics.FONT_XTINY, label, Graphics.COLOR_WHITE);
    }

    // Seite 3: weitere Daten am Standort
    private function drawWeather(dc as Graphics.Dc) as Void {
        var h = dc.getHeight();
        var extra = _data.extra;
        if (extra == null) {
            var msg = _data.demo ? "Im Test leer" : "Lade Wetterdaten...";
            text(dc, h / 2, Graphics.FONT_XTINY, msg, Graphics.COLOR_WHITE);
            return;
        }
        var c = extra["current"] as Dictionary;
        var dir = c["wind_direction_10m"];
        var from = dir == null ? "" : " " + COMPASS[((dir + 11.25) / 22.5).toNumber() % DIRS];
        var vis = c["visibility"];
        var visText = vis == null ? "--" : (vis < 1000 ? vis.format("%.0f") + " m" : (vis / 1000.0).format("%.0f") + " km");

        text(dc, h * 0.17, Graphics.FONT_SMALL, fmt(c["temperature_2m"]) + "°C", Graphics.COLOR_WHITE);
        text(dc, h * 0.29, Graphics.FONT_XTINY, "gefühlt " + fmt(c["apparent_temperature"]) + "°C", Graphics.COLOR_LT_GRAY);
        text(dc, h * 0.40, Graphics.FONT_XTINY, "Wind " + fmt(c["wind_speed_10m"]) + " km/h" + from, Graphics.COLOR_WHITE);
        text(dc, h * 0.50, Graphics.FONT_XTINY, "Böen " + fmt(c["wind_gusts_10m"]) + " km/h", Graphics.COLOR_WHITE);
        text(dc, h * 0.60, Graphics.FONT_XTINY, "Regenrisiko " + fmt(c["precipitation_probability"]) + " %", Graphics.COLOR_WHITE);
        text(dc, h * 0.70, Graphics.FONT_XTINY, "Sicht " + visText, Graphics.COLOR_WHITE);
        var t = thunder(extra);
        text(dc, h * 0.82, Graphics.FONT_XTINY, t == null ? "Gewitter: nein (3h)" : t,
            t == null ? Graphics.COLOR_LT_GRAY : Graphics.COLOR_RED);
    }

    private function fmt(v) as String {
        return v == null ? "--" : v.format("%.0f");
    }

    private function isThunder(code, cape, prob) as Boolean {
        if (code != null && code >= 95) { return true; }
        return cape != null && prob != null && cape >= 1000 && prob >= 30;
    }

    // gleiche Schwellen wie in der Wetter-App; Modellprognose, keine amtliche Warnung
    private function thunder(extra as Dictionary) as String? {
        var c = extra["current"] as Dictionary;
        if (isThunder(c["weather_code"], c["cape"], c["precipitation_probability"])) {
            return "GEWITTER jetzt!";
        }
        var hourly = extra["hourly"] as Dictionary?;
        if (hourly == null) { return null; }
        var t = hourly["time"] as Array;
        var now = Time.now().value();
        for (var i = 0; i < t.size(); i++) {
            var ahead = t[i] - now;
            if (ahead <= 0 || ahead > 10800) { continue; }
            if (isThunder(hourly["weather_code"][i], hourly["cape"][i], hourly["precipitation_probability"][i])) {
                return "Gewitter in " + (ahead / 60) + "'";
            }
        }
        return null;
    }
}

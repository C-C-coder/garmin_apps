import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.WatchUi;

// Regen als Flaechen ueber der Garmin-Karte, Norden oben

// so viele km zeigt die Karte in der Breite (am Foto der fenix 8 ausgemessen)
const MAP_KM = 53.5;
class RainMap extends WatchUi.MapView {
    private var _data as RainData;
    private var _step as Number = 0;
    private var _lat as Double;
    private var _lon as Double;

    function initialize(data as RainData) {
        MapView.initialize();
        _data = data;
        var pos = data.position() as Array;
        _lat = pos[0];
        _lon = pos[1];
        setMapMode(WatchUi.MAP_MODE_PREVIEW);
        setMapVisibleArea(at(31.0, 315.0), at(31.0, 135.0));   // ca. 22 km je Richtung
        setScreenVisibleArea(0, 0, System.getDeviceSettings().screenWidth, System.getDeviceSettings().screenHeight);
        mark();
    }

    // Punkt in km Entfernung und Grad Richtung
    private function at(km as Float, bearing as Float) as Position.Location {
        var b = bearing * Math.PI / 180;
        return new Position.Location({
            :latitude => _lat + km / 111.32 * Math.cos(b),
            :longitude => _lon + km / (111.32 * Math.cos(_lat * Math.PI / 180)) * Math.sin(b),
            :format => :degrees
        });
    }

    // nur der eigene Standort ist ein echter Kartenmarker
    private function mark() as Void {
        var m = new WatchUi.MapMarker(at(0.0, 0.0));
        m.setIcon(WatchUi.loadResource(Rez.Drawables.Me), 9, 9);
        setMapMarker(m);
    }

    // halbtransparent, damit Orte und Strassen lesbar bleiben
    private function fillColor(v) as Number {
        if (v < 0.2) { return Graphics.createColor(90, 0, 190, 255); }
        if (v < 1.0) { return Graphics.createColor(110, 0, 70, 255); }
        if (v < 2.5) { return Graphics.createColor(130, 255, 200, 0); }
        return Graphics.createColor(150, 255, 0, 0);
    }

    // Ringsektoren aus den Radarpunkten
    private function drawAreas(dc as Graphics.Dc) as Void {
        var slot = _data.firstSlot() + _step;
        var cx = dc.getWidth() / 2.0;
        var cy = dc.getHeight() / 2.0;
        var ppk = dc.getWidth() / MAP_KM;
        for (var r = 0; r < 7 && r < _data.cells.size(); r++) {
            var inner = R_IN[r] * ppk;
            var outer = (r == 6 ? 22.5 : R_OUT[r]) * ppk;
            var half = Math.PI / R_DIRS[r];
            for (var d = 0; d < R_DIRS[r]; d++) {
                var vals = _data.cells[r][d] as Array?;
                if (vals == null || slot >= vals.size() || vals[slot] < WET) { continue; }
                var mid = d * 2 * Math.PI / R_DIRS[r];
                var s1 = Math.sin(mid - half);
                var c1 = Math.cos(mid - half);
                var s2 = Math.sin(mid);
                var c2 = Math.cos(mid);
                var s3 = Math.sin(mid + half);
                var c3 = Math.cos(mid + half);
                dc.setFill(fillColor(vals[slot]));
                dc.fillPolygon([
                    [cx + inner * s1, cy - inner * c1], [cx + outer * s1, cy - outer * c1],
                    [cx + outer * s2, cy - outer * c2], [cx + outer * s3, cy - outer * c3],
                    [cx + inner * s3, cy - inner * c3], [cx + inner * s2, cy - inner * c2]
                ]);
            }
        }
        if (slot < _data.center.size() && _data.center[slot] >= WET) {
            dc.setFill(fillColor(_data.center[slot]));
            dc.fillCircle(cx, cy, R_IN[0] * ppk);
        }
        dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, cy, 20 * ppk);
    }

    function stepTime() as Void {
        _step++;
        if (_data.firstSlot() + _step >= _data.times.size()) { _step = 0; }
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        MapView.onUpdate(dc);
        drawAreas(dc);
        var label = _step == 0 ? "jetzt" : "+" + (_step * 15) + "'";
        if (_data.demo) { label = "TEST " + label; }
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.drawText(dc.getWidth() / 2, dc.getHeight() * 0.84, Graphics.FONT_XTINY, label,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}

class RainMapDelegate extends WatchUi.BehaviorDelegate {
    private var _map as RainMap;
    function initialize(map as RainMap) {
        BehaviorDelegate.initialize();
        _map = map;
    }
    function onSelect() as Boolean { _map.stepTime(); return true; }
    function onBack() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
        return true;
    }
}

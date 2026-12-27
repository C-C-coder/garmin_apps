import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.WatchUi;

// Regen als Punkte auf der Garmin-Karte, Norden oben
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

    private function marker(location as Position.Location, icon) as WatchUi.MapMarker {
        var m = new WatchUi.MapMarker(location);
        m.setIcon(WatchUi.loadResource(icon), 9, 9);
        return m;
    }

    private function dot(v) {
        if (v < 0.2) { return Rez.Drawables.Dot1; }
        if (v < 1.0) { return Rez.Drawables.Dot2; }
        if (v < 2.5) { return Rez.Drawables.Dot3; }
        return Rez.Drawables.Dot4;
    }

    private function mark() as Void {
        clear();
        var slot = _data.firstSlot() + _step;
        var markers = [] as Array<WatchUi.MapMarker>;
        for (var r = 0; r < _data.grid.size(); r++) {
            for (var d = 0; d < DIRS; d++) {
                var vals = _data.grid[r][d] as Array;
                if (slot < vals.size() && vals[slot] >= WET) {
                    markers.add(marker(at((r + 1) * RING_KM, d * 360.0 / DIRS), dot(vals[slot])));
                }
            }
        }
        var rainHere = slot < _data.center.size() && _data.center[slot] >= WET;
        markers.add(marker(at(0.0, 0.0), rainHere ? dot(_data.center[slot]) : Rez.Drawables.Me));
        setMapMarker(markers);
    }

    function stepTime() as Void {
        _step++;
        if (_data.firstSlot() + _step >= _data.times.size()) { _step = 0; }
        mark();
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        MapView.onUpdate(dc);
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

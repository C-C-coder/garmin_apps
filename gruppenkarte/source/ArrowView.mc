import Toybox.Attention;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Sensor;
import Toybox.Timer;
import Toybox.WatchUi;

// Nur Richtung und Entfernung: fuer Konzert und wegloses Gelaende
class ArrowView extends WatchUi.View {
    private var _g as Group;
    private var _id as String;
    private var _timer as Timer.Timer = new Timer.Timer();
    private var _near as Boolean = false;

    function initialize(g as Group, id as String) {
        View.initialize();
        _g = g;
        _id = id;
    }

    function onShow() as Void { _timer.start(method(:tick), 250, true); }
    function onHide() as Void { _timer.stop(); }
    function tick() as Void { WatchUi.requestUpdate(); }

    // Blickrichtung: Kompass, ersatzweise Gehrichtung
    private function heading() as Float? {
        var h = Sensor.getInfo().heading;
        return h != null ? h : _g.course;
    }

    private function text(dc as Graphics.Dc, y as Float, f, str as String, color as Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(dc.getWidth() / 2, (dc.getHeight() * y).toNumber(), f, str, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();
        var p = _g.person(_id);
        if (p == null || _g.lat == null) {
            text(dc, 0.5, Graphics.FONT_SMALL, p == null ? "Person fehlt" : "Suche GPS", Graphics.COLOR_WHITE);
            return;
        }
        text(dc, 0.11, Graphics.FONT_SMALL, p.name, Graphics.COLOR_WHITE);
        if (p.stale()) { text(dc, 0.19, Graphics.FONT_XTINY, "Letzte bekannte Position", Graphics.COLOR_YELLOW); }
        var dist = Geo.distance(_g.lat, _g.lon, p.lat, p.lon);
        var head = heading();
        var cx = dc.getWidth() / 2;
        var cy = (dc.getHeight() * 0.45).toNumber();
        var r = dc.getWidth() * 0.23;
        if (dist < 15) {
            // GPS ist nicht genauer, ein Pfeil wuerde hier nur raten
            text(dc, 0.45, Graphics.FONT_LARGE, "GANZ NAH", Graphics.COLOR_GREEN);
        } else if (head == null) {
            text(dc, 0.45, Graphics.FONT_SMALL, "Kein Kompass", Graphics.COLOR_YELLOW);
        } else {
            var a = Geo.bearing(_g.lat, _g.lon, p.lat, p.lon) - head;
            var shape = [[0.0, -1.0], [0.6, 0.7], [0.0, 0.35], [-0.6, 0.7]];
            var pts = [];
            for (var i = 0; i < shape.size(); i++) {
                var x = shape[i][0] * r;
                var y = shape[i][1] * r;
                pts.add([cx + x * Math.cos(a) - y * Math.sin(a), cy + x * Math.sin(a) + y * Math.cos(a)]);
            }
            dc.setColor(p.stale() ? Graphics.COLOR_DK_GRAY : Graphics.COLOR_GREEN, Graphics.COLOR_TRANSPARENT);
            dc.fillPolygon(pts);
        }
        if (dist < 25 && !_near && Attention has :vibrate) {
            Attention.vibrate([new Attention.VibeProfile(75, 600)]);
        }
        _near = dist < 25 || (_near && dist < 50);
        text(dc, 0.72, Graphics.FONT_NUMBER_MILD, dist < 1000 ? dist.toNumber().toString() : (dist / 1000).format("%.1f"), Graphics.COLOR_WHITE);
        text(dc, 0.82, Graphics.FONT_XTINY, dist < 1000 ? "Meter" : "Kilometer", Graphics.COLOR_LT_GRAY);
        text(dc, 0.90, Graphics.FONT_XTINY, Geo.age(p.age()), p.stale() ? Graphics.COLOR_RED : Graphics.COLOR_LT_GRAY);
    }
}

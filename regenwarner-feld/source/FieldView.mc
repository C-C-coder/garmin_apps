import Toybox.Activity;
import Toybox.Application;
import Toybox.Background;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.WatchUi;

const DIR8 = ["N", "NO", "O", "SO", "S", "SW", "W", "NW"];

class FieldView extends WatchUi.DataField {
    private var _tick as Number = 0;
    private var _warned as Boolean = false;
    private var _asked as Boolean = false;

    function initialize() { DataField.initialize(); }

    // laeuft jede Sekunde waehrend der Aktivitaet
    function compute(info as Activity.Info) as Void {
        if ((!_asked || _tick % 30 == 0) && info.currentLocation != null) {
            var deg = (info.currentLocation as Toybox.Position.Location).toDegrees();
            Application.Storage.setValue("pos", [deg[0], deg[1]]);
            if (!_asked) {
                _asked = true;
                loadNow();
            }
        }
        if (_tick % 10 == 0) { warnIfNeeded(); }
        _tick++;
    }

    // erster Abruf sofort; Garmin verlangt 5 Minuten Abstand zum vorigen
    private function loadNow() as Void {
        var at = Time.now();
        var last = Background.getLastTemporalEventTime();
        if (last != null) {
            var next = last.add(new Time.Duration(300));
            if (next.greaterThan(at)) { at = next as Time.Moment; }
        }
        Background.registerForTemporalEvent(at);
    }

    private function data() as Dictionary? {
        var d = Application.Storage.getValue("rain") as Dictionary?;
        // aelter als 20 Minuten: lieber nichts zeigen als Falsches
        if (d == null || Time.now().value() - (d["at"] as Number) > 1200) { return null; }
        return d;
    }

    // Minuten bis zum Niederschlag, -1 = keiner
    private function minutes(d as Dictionary) as Number {
        var start = d["start"] as Number;
        if (start < 0) { start = d["front"] as Number; }
        if (start < 0) { return -1; }
        var m = (start - Time.now().value()) / 60;
        return m > 0 ? m.toNumber() : 0;
    }

    private function name(d as Dictionary) as String {
        var kind = d["kind"] as Number;
        if (kind == 1) { return "Schnee"; }
        if (kind == 2) { return "Schneeregen"; }
        if (kind == 3) { return "Eisregen"; }
        var max = d["max"] as Float;
        if (max >= 2.5) { return "Starkregen"; }
        if (max > 0 && max < 0.2) { return "Niesel"; }
        return "Regen";
    }

    private function warnIfNeeded() as Void {
        var d = data();
        if (d == null) { return; }
        var m = minutes(d);
        var soon = m >= 0 && m <= 60;
        // Hinweisfenster: muss in den Aktivitaets-Einstellungen erlaubt sein
        if (soon && !_warned && (WatchUi.DataField has :showAlert)) {
            showAlert(new FieldAlert(name(d) + (m == 0 ? " jetzt" : " in " + m + " min")));
        }
        _warned = soon;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        var back = getBackgroundColor();
        var fore = back == Graphics.COLOR_BLACK ? Graphics.COLOR_WHITE : Graphics.COLOR_BLACK;
        dc.setColor(fore, back);
        dc.clear();

        var top = "Regen";
        var main = "--";
        var bottom = "warte auf Daten";
        var d = data();
        if (d != null) {
            var m = minutes(d);
            if (m >= 0) {
                top = name(d);
                main = m == 0 ? "jetzt" : m + " min";
                var dir = d["dir"] as Number;
                bottom = dir >= 0 ? "aus " + DIR8[dir] : "am Standort";
            } else {
                top = "3 h";
                main = "Trocken";
                var near = d["nearDir"] as Number;
                bottom = near >= 0 ? "Regen " + d["nearKm"] + " km " + DIR8[near] : "15 km trocken";
            }
        }

        var w = dc.getWidth();
        var h = dc.getHeight();
        dc.setColor(fore, Graphics.COLOR_TRANSPARENT);
        if (h < 90) {
            // kleines Feld: Art und Zeit
            line(dc, h * 0.25, Graphics.FONT_XTINY, top);
            line(dc, h * 0.68, w < 130 ? Graphics.FONT_SMALL : Graphics.FONT_MEDIUM, main);
        } else {
            line(dc, h * 0.22, Graphics.FONT_XTINY, top);
            line(dc, h * 0.50, Graphics.FONT_MEDIUM, main);
            line(dc, h * 0.78, Graphics.FONT_XTINY, bottom);
        }
    }

    private function line(dc as Graphics.Dc, y, font, s as String) as Void {
        dc.drawText(dc.getWidth() / 2, y, font, s,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}

class FieldAlert extends WatchUi.DataFieldAlert {
    private var _text as String;

    function initialize(text as String) {
        DataFieldAlert.initialize();
        _text = text;
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        dc.drawText(dc.getWidth() / 2, dc.getHeight() / 2, Graphics.FONT_MEDIUM, _text,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}

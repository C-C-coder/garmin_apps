import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

// Versuch: die Kartenansicht erst ueber diesen Startbildschirm oeffnen.
// Als erste Ansicht der App blieb die Garmin-Karte auf der Uhr leer.
class StartView extends WatchUi.View {
    function initialize() { View.initialize(); }

    function onUpdate(dc as Graphics.Dc) as Void {
        var c = dc.getWidth() / 2;
        var h = dc.getHeight();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var f = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        dc.drawText(c, h * 0.40, Graphics.FONT_MEDIUM, "TourCheck", f);
        dc.setColor(Graphics.COLOR_YELLOW, Graphics.COLOR_TRANSPARENT);
        dc.drawText(c, h * 0.62, Graphics.FONT_XTINY, "START = Karte", f);
    }
}

class StartDelegate extends WatchUi.BehaviorDelegate {
    private var _app as TourApp;

    function initialize(app as TourApp) {
        BehaviorDelegate.initialize();
        _app = app;
    }

    function onSelect() as Boolean {
        WatchUi.pushView(_app.map, new TourMapDelegate(_app), WatchUi.SLIDE_LEFT);
        return true;
    }
}

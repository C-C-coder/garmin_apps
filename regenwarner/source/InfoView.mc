import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

// Quellenangabe (CC BY 4.0), Haftungshinweis und Datenschutz
const INFO = [
    "Daten: GeoSphere Austria und Open-Meteo.com, aufbereitet. Lizenz CC BY 4.0",
    "Kein amtlicher Warndienst. Alle Angaben ohne Gewähr.",
    "Dein Standort wird nur zur Wetterabfrage an diese Dienste gesendet."
];

class InfoView extends WatchUi.View {
    var page as Number = 0;

    function initialize() { View.initialize(); }

    function onUpdate(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var area = new WatchUi.TextArea({
            :text => INFO[page], :color => Graphics.COLOR_WHITE,
            :font => [Graphics.FONT_SMALL, Graphics.FONT_XTINY],
            :locX => w * 0.16, :locY => h * 0.2, :width => w * 0.68, :height => h * 0.6,
            :justification => Graphics.TEXT_JUSTIFY_CENTER
        });
        area.draw(dc);
        dc.drawText(w / 2, h * 0.86, Graphics.FONT_XTINY, (page + 1) + "/" + INFO.size(),
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}

class InfoDelegate extends WatchUi.BehaviorDelegate {
    private var _view as InfoView;

    function initialize(view as InfoView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    private function turn(by as Number) as Boolean {
        _view.page = (_view.page + by + INFO.size()) % INFO.size();
        WatchUi.requestUpdate();
        return true;
    }

    function onNextPage() as Boolean { return turn(1); }
    function onPreviousPage() as Boolean { return turn(-1); }
    function onSelect() as Boolean { return turn(1); }
    function onBack() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_IMMEDIATE);
        return true;
    }
}

import Toybox.Application;
import Toybox.Attention;
import Toybox.Communications;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

// Nachrichten Handy -> Uhr: {"t"=>"f","s"=>Nr,"w"=>Breite,"h"=>Hoehe,"d"=>[Int,...]}  Testbild
//                           {"t"=>"ok"}                                        Ausloeser bestaetigt
// Uhr -> Handy:             {"t"=>"hi"}, {"t"=>"a","s"=>Nr}, {"t"=>"shot"}
class MessApp extends Application.AppBase {
    var view;

    function initialize() {
        AppBase.initialize();
    }

    function onStart(state) {
        view = new MessView();
        Communications.registerForPhoneAppMessages(method(:onPhone));
        send({"t" => "hi"});
    }

    function getInitialView() {
        return [view, new MessDelegate()];
    }

    function onPhone(msg as Communications.PhoneAppMessage) as Void {
        var data = msg.data;
        if (!(data instanceof Dictionary)) {
            return;
        }
        if ("f".equals(data["t"])) {
            view.addFrame(data);
            send({"t" => "a", "s" => data["s"]});
        } else if ("ok".equals(data["t"])) {
            view.shotConfirmed();
            buzz(300);
        }
    }

    function send(data) {
        Communications.transmit(data, null, new SendListener());
    }

    function buzz(ms) {
        if (Attention has :vibrate) {
            Attention.vibrate([new Attention.VibeProfile(75, ms)]);
        }
    }

    function shutter() {
        buzz(80);
        view.shotStarted();
        send({"t" => "shot"});
    }
}

class SendListener extends Communications.ConnectionListener {
    function initialize() {
        ConnectionListener.initialize();
    }

    function onComplete() {
    }

    function onError() {
    }
}

class MessDelegate extends WatchUi.BehaviorDelegate {
    function initialize() {
        BehaviorDelegate.initialize();
    }

    // START-Taste bzw. Tippen = Test-Ausloeser
    function onSelect() {
        (Application.getApp() as MessApp).shutter();
        return true;
    }
}

class MessView extends WatchUi.View {
    hidden var _frame = null;
    hidden var _times = [];
    hidden var _count = 0;
    hidden var _shotStart = null;
    hidden var _shotText = "START = Ausloeser";

    function initialize() {
        View.initialize();
    }

    function addFrame(data) {
        _frame = data;
        _count += 1;
        _times.add(System.getTimer());
        if (_times.size() > 6) {
            _times = _times.slice(1, null);
        }
        WatchUi.requestUpdate();
    }

    function shotStarted() {
        _shotStart = System.getTimer();
        _shotText = "gesendet...";
        WatchUi.requestUpdate();
    }

    function shotConfirmed() {
        if (_shotStart != null) {
            _shotText = "Antwort " + (System.getTimer() - _shotStart) + " ms";
            _shotStart = null;
            WatchUi.requestUpdate();
        }
    }

    function onUpdate(dc) {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var cx = dc.getWidth() / 2;
        var height = dc.getHeight();

        if (_frame == null) {
            dc.drawText(cx, height / 2, Graphics.FONT_SMALL, "Warte aufs Handy",
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        } else {
            drawFrame(dc);
        }

        var rate = "--";
        if (_times.size() > 1) {
            var span = _times[_times.size() - 1] - _times[0];
            if (span > 0) {
                rate = ((_times.size() - 1) * 1000.0 / span).format("%.2f");
            }
        }
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.drawText(cx, height * 0.06, Graphics.FONT_XTINY, rate + " Bilder/s  #" + _count,
            Graphics.TEXT_JUSTIFY_CENTER);
        dc.drawText(cx, height * 0.84, Graphics.FONT_XTINY, _shotText, Graphics.TEXT_JUSTIFY_CENTER);
    }

    // 2 Bit je Pixel (4 Graustufen), 16 Pixel je Int. Gleiche Nachbarn werden als ein Balken gezeichnet.
    hidden function drawFrame(dc) {
        var w = _frame["w"];
        var h = _frame["h"];
        var d = _frame["d"];
        var colors = [Graphics.COLOR_BLACK, Graphics.COLOR_DK_GRAY, Graphics.COLOR_LT_GRAY, Graphics.COLOR_WHITE];
        var scale = (dc.getWidth() * 0.7).toNumber() / w;
        var x0 = (dc.getWidth() - w * scale) / 2;
        var y0 = (dc.getHeight() - h * scale) / 2;
        var i = 0;
        for (var y = 0; y < h; y += 1) {
            var start = 0;
            var last = -1;
            for (var x = 0; x < w; x += 1) {
                var c = (d[i / 16] >> ((i % 16) * 2)) & 3;
                i += 1;
                if (c != last) {
                    if (last >= 0) {
                        dc.setColor(colors[last], colors[last]);
                        dc.fillRectangle(x0 + start * scale, y0 + y * scale, (x - start) * scale, scale);
                    }
                    start = x;
                    last = c;
                }
            }
            dc.setColor(colors[last], colors[last]);
            dc.fillRectangle(x0 + start * scale, y0 + y * scale, (w - start) * scale, scale);
        }
    }
}

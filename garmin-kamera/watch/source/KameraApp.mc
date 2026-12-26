import Toybox.Application;
import Toybox.Attention;
import Toybox.Communications;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

// Handy -> Uhr: {"t"=>"f","s"=>Nr,"w","h","c"=>1 Farbe|0 Grau,"d"=>String (1 Zeichen je Pixel, Wert+48),
//                "z"=>Zoom*10,"b"=>Helligkeit -2..2}
//               {"t"=>"saved"} / {"t"=>"err"}
// Uhr -> Handy: hi, bye, a (Bild fertig), shot, zoom (v = Zoom*10), light (v), focus (x,y in Promille)
class KameraApp extends Application.AppBase {
    var view;
    hidden var _watchdog;

    function initialize() {
        AppBase.initialize();
    }

    function onStart(state) {
        view = new KameraView();
        Communications.registerForPhoneAppMessages(method(:onPhone));
        send({"t" => "hi"});
        _watchdog = new Timer.Timer();
        _watchdog.start(method(:onWatchdog), 4000, true);
    }

    function onStop(state) {
        _watchdog.stop();
        send({"t" => "bye"});
    }

    function getInitialView() {
        return [view, new KameraDelegate()];
    }

    // Kommt laenger kein Bild, beim Handy wieder anklopfen
    function onWatchdog() as Void {
        if (System.getTimer() - view.lastFrame > 6000) {
            send({"t" => "hi"});
        }
    }

    function onPhone(msg as Communications.PhoneAppMessage) as Void {
        var data = msg.data;
        if (!(data instanceof Dictionary)) {
            return;
        }
        var type = data["t"];
        if ("f".equals(type)) {
            view.setFrame(data);
        } else if ("saved".equals(type)) {
            view.shotDone("Gespeichert");
            buzz(350);
        } else if ("err".equals(type)) {
            view.shotDone("Foto fehlgeschlagen");
            buzz(800);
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
        view.showNote("Foto...");
        send({"t" => "shot"});
    }

    function nextZoom() {
        var steps = [6, 10, 20, 30];
        var next = steps[0];
        for (var i = 0; i < steps.size(); i += 1) {
            if (steps[i] > view.zoom) {
                next = steps[i];
                break;
            }
        }
        view.zoom = next;
        view.showNote("Zoom " + view.zoomText());
        send({"t" => "zoom", "v" => next});
    }

    function nextLight() {
        view.light = view.light >= 2 ? -2 : view.light + 1;
        view.showNote("Helligkeit " + view.light);
        send({"t" => "light", "v" => view.light});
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

// START = Foto, UP = Zoom, DOWN = Helligkeit, Tippen ins Bild = Fokus,
// Tippen oben = Zoom, Tippen unten = Helligkeit
class KameraDelegate extends WatchUi.BehaviorDelegate {
    function initialize() {
        BehaviorDelegate.initialize();
    }

    function onKey(event) {
        var app = Application.getApp() as KameraApp;
        var key = event.getKey();
        if (key == WatchUi.KEY_ENTER) {
            app.shutter();
            return true;
        }
        if (key == WatchUi.KEY_UP) {
            app.nextZoom();
            return true;
        }
        if (key == WatchUi.KEY_DOWN) {
            app.nextLight();
            return true;
        }
        return false;
    }

    function onTap(event) {
        var app = Application.getApp() as KameraApp;
        var p = event.getCoordinates();
        var view = app.view;
        if (view.dw > 0 && p[0] >= view.x0 && p[0] < view.x0 + view.dw && p[1] >= view.y0 && p[1] < view.y0 + view.dh) {
            var x = (p[0] - view.x0) * 1000 / view.dw;
            var y = (p[1] - view.y0) * 1000 / view.dh;
            view.showNote("Fokus");
            app.send({"t" => "focus", "x" => x, "y" => y});
        } else if (p[1] < view.screen / 2) {
            app.nextZoom();
        } else {
            app.nextLight();
        }
        return true;
    }
}

class KameraView extends WatchUi.View {
    var zoom = 10;
    var light = 0;
    var x0 = 0;
    var y0 = 0;
    var dw = 0;
    var dh = 0;
    var screen = 454;
    var lastFrame = 0;

    // Bild wird in Haeppchen in einen Puffer gezeichnet, sonst bricht die Uhr ab (Watchdog)
    hidden var _timer;
    hidden var _shown = null;
    hidden var _back = null;
    hidden var _pixels = null;
    hidden var _w = 0;
    hidden var _h = 0;
    hidden var _bw = 0;
    hidden var _bh = 0;
    hidden var _row = 0;
    hidden var _color = 1;
    hidden var _seq = 0;
    hidden var _note = null;
    hidden var _noteAt = 0;

    function initialize() {
        View.initialize();
        _timer = new Timer.Timer();
        screen = System.getDeviceSettings().screenWidth;
    }

    function zoomText() {
        return (zoom / 10.0).format("%.1f") + "x";
    }

    function showNote(text) {
        _note = text;
        _noteAt = System.getTimer();
        WatchUi.requestUpdate();
    }

    function shotDone(text) {
        showNote(text);
    }

    function setFrame(data) {
        lastFrame = System.getTimer();
        _timer.stop();
        _w = data["w"];
        _h = data["h"];
        _color = data["c"];
        _seq = data["s"];
        zoom = data["z"];
        light = data["b"];
        _pixels = data["d"].toCharArray();
        // groesstes Rechteck im Seitenverhaeltnis, das in die runde Anzeige passt
        var scale = screen * 0.96 / Math.sqrt(_w * _w + _h * _h);
        _bw = (_w * scale).toNumber();
        _bh = (_h * scale).toNumber();
        _back = Graphics.createBufferedBitmap({:width => _bw, :height => _bh}).get();
        _row = 0;
        _timer.start(method(:drawChunk), 50, true);
    }

    function drawChunk() as Void {
        var dc = _back.getDc();
        var budget = 2400;
        while (_row < _h && budget > 0) {
            var y = _row * _bh / _h;
            var height = (_row + 1) * _bh / _h - y;
            var offset = _row * _w;
            var start = 0;
            var last = _pixels[offset];
            for (var x = 1; x <= _w; x += 1) {
                var c = x < _w ? _pixels[offset + x] : null;
                if (c != last) {
                    var color = toColor(last.toNumber() - 48);
                    dc.setColor(color, color);
                    var left = start * _bw / _w;
                    dc.fillRectangle(left, y, x * _bw / _w - left, height);
                    start = x;
                    last = c;
                }
            }
            _row += 1;
            budget -= _w;
        }
        if (_row >= _h) {
            _timer.stop();
            _shown = _back;
            dw = _bw;
            dh = _bh;
            _pixels = null;
            (Application.getApp() as KameraApp).send({"t" => "a", "s" => _seq});
            WatchUi.requestUpdate();
        }
    }

    // Farbe: 2 Bit je Kanal (64 Farben), Grau: 64 Stufen
    hidden function toColor(v) {
        if (_color == 1) {
            return (((v >> 4) & 3) * 85 << 16) | (((v >> 2) & 3) * 85 << 8) | ((v & 3) * 85);
        }
        var g = v * 255 / 63;
        return (g << 16) | (g << 8) | g;
    }

    function onUpdate(dc) {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var cx = dc.getWidth() / 2;
        var height = dc.getHeight();
        if (_shown == null) {
            dc.drawText(cx, height / 2, Graphics.FONT_SMALL, "Warte aufs Handy",
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        } else {
            x0 = (dc.getWidth() - dw) / 2;
            y0 = (height - dh) / 2;
            dc.drawBitmap(x0, y0, _shown);
        }
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.drawText(cx, height * 0.04, Graphics.FONT_XTINY, zoomText(), Graphics.TEXT_JUSTIFY_CENTER);
        var bottom = "H " + light;
        if (_note != null && System.getTimer() - _noteAt < 3000) {
            bottom = _note;
        }
        dc.drawText(cx, height * 0.86, Graphics.FONT_XTINY, bottom, Graphics.TEXT_JUSTIFY_CENTER);
    }
}

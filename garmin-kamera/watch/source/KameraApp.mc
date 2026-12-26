import Toybox.Application;
import Toybox.Application.Storage;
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
// Uhr -> Handy: hi, bye, a (Bild fertig), shot (n = Anzahl), zoom (v = Zoom*10), light (v),
//               focus (x,y in Promille), set (k = cam|flash|torch|size|color, v)
// Im Bild-Paket ausserdem: "zs"=>moegliche Zoomstufen, "f"=>Front, "fl"=>Blitz, "to"=>Dauerlicht, "sz"=>Stufe
class KameraApp extends Application.AppBase {
    var view;
    hidden var _watchdog;
    hidden var _countdown;
    hidden var _left = 0;
    var timerSeconds = 0;
    var burst = 1;

    function initialize() {
        AppBase.initialize();
    }

    function onStart(state) {
        view = new KameraView();
        var t = Storage.getValue("timer");
        var n = Storage.getValue("burst");
        var g = Storage.getValue("grid");
        timerSeconds = t == null ? 0 : t;
        burst = n == null ? 1 : n;
        view.grid = g == null ? false : g;
        _countdown = new Timer.Timer();
        Communications.registerForPhoneAppMessages(method(:onPhone));
        send({"t" => "hi"});
        _watchdog = new Timer.Timer();
        _watchdog.start(method(:onWatchdog), 4000, true);
    }

    function onStop(state) {
        _watchdog.stop();
        _countdown.stop();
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
            view.showNote(data["n"] > 1 ? data["n"] + " Fotos gespeichert" : "Gespeichert");
            buzz(350);
        } else if ("err".equals(type)) {
            view.showNote("Foto fehlgeschlagen");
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

    // Ausloesen; ein zweiter Druck bricht den Selbstauslöser ab
    function shutter() {
        if (_left > 0) {
            _left = 0;
            _countdown.stop();
            buzz(80);
            view.showNote("Abgebrochen");
            return;
        }
        buzz(80);
        if (timerSeconds == 0) {
            takePhoto();
        } else {
            _left = timerSeconds;
            view.showNote("in " + _left + " s");
            _countdown.start(method(:onCountdown), 1000, true);
        }
    }

    function onCountdown() as Void {
        _left -= 1;
        if (_left > 0) {
            buzz(_left <= 3 ? 150 : 60);
            view.showNote("in " + _left + " s");
        } else {
            _countdown.stop();
            buzz(200);
            takePhoto();
        }
    }

    function takePhoto() {
        view.showNote("Foto...");
        send({"t" => "shot", "n" => burst});
    }

    function set(key, value) {
        send({"t" => "set", "k" => key, "v" => value});
    }

    // Stufen kommen vom Handy, damit nur angezeigt wird, was die Kamera kann
    function nextZoom() {
        var steps = view.zoomSteps;
        var next = steps[0];
        for (var i = 0; i < steps.size(); i += 1) {
            if (steps[i] > view.zoom) {
                next = steps[i];
                break;
            }
        }
        view.zoom = next;
        view.hold();
        view.showNote("Zoom " + view.zoomText());
        send({"t" => "zoom", "v" => next});
    }

    function nextLight() {
        view.light = view.light >= 2 ? -2 : view.light + 1;
        view.hold();
        view.showNote("Helligkeit " + view.light);
        send({"t" => "light", "v" => view.light});
    }

    function openMenu() {
        var menu = new WatchUi.Menu2({:title => "Kamera"});
        var ids = [:timer, :burst, :cam, :flash, :torch, :grid, :size, :color];
        var names = ["Selbstauslöser", "Serie", "Kamera", "Blitz", "Dauerlicht", "Raster", "Vorschau", "Vorschaufarbe"];
        for (var i = 0; i < ids.size(); i += 1) {
            menu.addItem(new WatchUi.MenuItem(names[i], label(ids[i]), ids[i], {}));
        }
        WatchUi.pushView(menu, new KameraMenuDelegate(), WatchUi.SLIDE_UP);
    }

    function label(id) {
        if (id == :timer) { return timerSeconds == 0 ? "Aus" : timerSeconds + " s"; }
        if (id == :burst) { return burst == 1 ? "Einzelfoto" : burst + " Fotos"; }
        if (id == :cam) { return view.front ? "Front" : "Rück"; }
        if (id == :flash) { return ["Aus", "Auto", "An"][view.flash]; }
        if (id == :torch) { return view.torch ? "An" : "Aus"; }
        if (id == :grid) { return view.grid ? "An" : "Aus"; }
        if (id == :size) { return ["Schnell", "Normal", "Scharf"][view.size]; }
        return view.color ? "Farbe" : "Grau";
    }

    function choose(id) {
        if (id == :timer) {
            timerSeconds = timerSeconds == 0 ? 3 : (timerSeconds == 3 ? 10 : 0);
            Storage.setValue("timer", timerSeconds);
        } else if (id == :burst) {
            burst = burst == 1 ? 3 : (burst == 3 ? 5 : 1);
            Storage.setValue("burst", burst);
        } else if (id == :cam) {
            view.front = !view.front;
            set("cam", view.front ? 1 : 0);
        } else if (id == :flash) {
            view.flash = (view.flash + 1) % 3;
            set("flash", view.flash);
        } else if (id == :torch) {
            view.torch = !view.torch;
            set("torch", view.torch ? 1 : 0);
        } else if (id == :grid) {
            view.grid = !view.grid;
            Storage.setValue("grid", view.grid);
        } else if (id == :size) {
            view.size = (view.size + 1) % 3;
            set("size", view.size);
        } else {
            view.color = !view.color;
            set("color", view.color ? 1 : 0);
        }
        view.hold();
    }
}

class KameraMenuDelegate extends WatchUi.Menu2InputDelegate {
    function initialize() {
        Menu2InputDelegate.initialize();
    }

    function onSelect(item) {
        var app = Application.getApp() as KameraApp;
        app.choose(item.getId());
        item.setSubLabel(app.label(item.getId()));
        WatchUi.requestUpdate();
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

// START = Foto, UP = Zoom, DOWN = Helligkeit, UP halten oder nach links wischen = Menue,
// Tippen ins Bild = Fokus, Tippen oben = Zoom, Tippen unten = Helligkeit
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
        if (key == WatchUi.KEY_MENU) {
            app.openMenu();
            return true;
        }
        return false;
    }

    function onMenu() {
        (Application.getApp() as KameraApp).openMenu();
        return true;
    }

    function onSwipe(event) {
        if (event.getDirection() == WatchUi.SWIPE_LEFT) {
            (Application.getApp() as KameraApp).openMenu();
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
    var zoomSteps = [10, 20, 30];
    var front = false;
    var flash = 0;
    var torch = false;
    var size = 1;
    var color = true;
    var grid = false;
    hidden var _heldAt = -5000;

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

    // Nach einer Eingabe kurz nicht von aelteren Bild-Paketen ueberschreiben lassen
    function hold() {
        _heldAt = System.getTimer();
    }

    function setFrame(data) {
        lastFrame = System.getTimer();
        _timer.stop();
        _w = data["w"];
        _h = data["h"];
        _color = data["c"];
        _seq = data["s"];
        zoomSteps = data["zs"];
        if (System.getTimer() - _heldAt > 2500) {
            zoom = data["z"];
            light = data["b"];
            front = data["f"] == 1;
            flash = data["fl"];
            torch = data["to"] == 1;
            size = data["sz"];
            color = data["c"] == 1;
        }
        _pixels = data["d"].toUtf8Array();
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
                    var color = toColor(last - 48);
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
            dc.drawText(cx, height / 2, Graphics.FONT_XTINY,
                "Warte aufs Handy\n\nHandy-App: Start\nUP halten: Menü",
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        } else {
            x0 = (dc.getWidth() - dw) / 2;
            y0 = (height - dh) / 2;
            dc.drawBitmap(x0, y0, _shown);
            if (grid) {
                dc.setColor(Graphics.COLOR_LT_GRAY, Graphics.COLOR_TRANSPARENT);
                for (var i = 1; i < 3; i += 1) {
                    dc.drawLine(x0 + dw * i / 3, y0, x0 + dw * i / 3, y0 + dh);
                    dc.drawLine(x0, y0 + dh * i / 3, x0 + dw, y0 + dh * i / 3);
                }
            }
        }
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.drawText(cx, height * 0.04, Graphics.FONT_XTINY, zoomText(), Graphics.TEXT_JUSTIFY_CENTER);
        var app = Application.getApp() as KameraApp;
        var bottom = "H " + light;
        if (app.timerSeconds > 0) {
            bottom += "  T " + app.timerSeconds + "s";
        }
        if (app.burst > 1) {
            bottom += "  x" + app.burst;
        }
        if (_note != null && System.getTimer() - _noteAt < 3000) {
            bottom = _note;
        }
        dc.drawText(cx, height * 0.86, Graphics.FONT_XTINY, bottom, Graphics.TEXT_JUSTIFY_CENTER);
    }
}

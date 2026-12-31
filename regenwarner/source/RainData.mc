import Toybox.Activity;
import Toybox.Application;
import Toybox.Attention;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Position;
import Toybox.System;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;

const SLOTS = 12;          // 12 x 15 min = 3 h
const DIRS = 16;           // Richtungen
const RINGS = 4;           // Ringe bei 5, 10, 15, 20 km
const RING_KM = 5.0;
const WET = 0.02;          // mm je 15 min, wie RAIN_THRESHOLD in der Wetter-App
const WARN_MIN = 60;

// Radarringe: Radius in km, Richtungen, Band von/bis in km. Ab Index 7 nur im 50-km-Modus.
const R_KM = [2.5, 5.0, 7.5, 10.0, 12.5, 15.0, 20.0, 30.0, 40.0, 50.0];
const R_DIRS = [16, 16, 16, 32, 32, 32, 16, 32, 32, 32];
const R_IN = [1.25, 3.75, 6.25, 8.75, 11.25, 13.75, 17.5, 25.0, 35.0, 45.0];
const R_OUT = [3.75, 6.25, 8.75, 11.25, 13.75, 17.5, 25.0, 35.0, 45.0, 55.0];
const BASE_RING = [1, 3, 5, 6];   // wo die 5/10/15/20-km-Ringe aus grid liegen
const CHUNK = 24;                 // Punkte je Abfrage

class RainData {
    var times as Array = [];        // Ende je Intervall (Unix-Sekunden)
    var center as Array = [];       // mm je Intervall am Standort
    var grid as Array = [];         // grid[ring][richtung] = Werte je Intervall
    var extra as Dictionary? = null; // weitere Wetterdaten (Open-Meteo)
    var status as String = "Suche GPS...";
    var source as String = "";
    var updated as String = "";
    private var _warnings as Array = [];     // amtlich: [art, stufe, start, ende]

    var cells as Array = [];       // cells[ring][richtung] = Werte oder null
    var wide as Boolean = false;   // 50-km-Radius

    private var _cellTime as Number = 0;
    private var _cellLat as Double = 0.0d;
    private var _cellLon as Double = 0.0d;
    private var _lastLoad as Number = 0;
    private var _loadLat as Double = 0.0d;
    private var _loadLon as Double = 0.0d;
    private var _queue as Array = [];   // noch zu ladende [ring, richtung]
    private var _chunk as Array = [];   // gerade angefragt
    private var _detailSince as Number = 0;
    private var _timer as Timer.Timer = new Timer.Timer();
    private var _lat as Double = 0.0d;
    private var _lon as Double = 0.0d;
    private var _hasPos as Boolean = false;
    private var _busySince as Number = 0;   // 0 = keine Abfrage offen
    private var _again as Boolean = false;
    private var _ring as Number = 0;
    private var _req as Array = [];        // angefragte Punkte [lat, lon] eines Rings
    private var _detailReq as Array = [];  // ... und eines Zwischenblocks
    private var _om as Boolean = false;    // Fallback Open-Meteo aktiv
    private var _newTimes as Array = [];
    private var _newCenter as Array = [];
    private var _newGrid as Array = [];
    private var _warned as Boolean = false;

    function initialize() {}

    function start() as Void {
        refresh();
        _timer.start(method(:refresh), 300000, true);
    }

    function stop() as Void {
        _timer.stop();
        Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPosition));
    }

    function refresh() as Void {
        // sofort mit der letzten bekannten Position laden ...
        var last = Position.getInfo();
        if (last.position != null && last.accuracy != Position.QUALITY_NOT_AVAILABLE) {
            useLocation(last.position as Position.Location);
        } else {
            var act = Activity.getActivityInfo();
            if (act != null && act.currentLocation != null) {
                useLocation(act.currentLocation as Position.Location);
            }
        }
        // ... und auf einen frischen GPS-Fix warten
        Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:onPosition));
        WatchUi.requestUpdate();
    }

    function onPosition(info as Position.Info) as Void {
        if (info.position == null || info.accuracy < Position.QUALITY_POOR) { return; }
        Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPosition));
        useLocation(info.position as Position.Location);
    }

    private function useLocation(location as Position.Location) as Void {
        var deg = location.toDegrees();
        // 180/180 = Uhr hat noch keine Position
        if (deg[0] > 90 || deg[0] < -90 || deg[1] >= 180 || deg[1] <= -180) { return; }
        _lat = deg[0];
        _lon = deg[1];
        _hasPos = true;
        if (center.size() == 0) { restore(); }
        var now = Time.now().value();
        var moved = far(_lat, _lon, _loadLat, _loadLon);
        if (_busySince != 0 && now - _busySince < 60) {
            if (moved) { _again = true; }
            return;
        }
        // nur neu laden, wenn alt, fehlgeschlagen oder deutlich weiter (ca. 1 km)
        if (moved || center.size() == 0 || !status.equals("") || now - _lastLoad >= 240) { load(); }
    }

    private function far(lat as Double, lon as Double, lat2 as Double, lon2 as Double) as Boolean {
        return (lat - lat2).abs() > 0.01 || (lon - lon2).abs() > 0.015;
    }

    // START-Taste: sofort neu laden, aber hoechstens alle 30 s
    function reload() as Void {
        if (Time.now().value() - _lastLoad >= 30) { _lastLoad = 0; }
        refresh();
    }

    private function load() as Void {
        _busySince = Time.now().value();
        _lastLoad = _busySince;
        _loadLat = _lat;
        _loadLon = _lon;
        _again = false;
        if (center.size() == 0) { status = "Lade Daten..."; }
        // ohne Daten zuerst nur den Standort holen, damit Seite 1 schnell da ist
        _ring = grid.size() == 0 ? -1 : 0;
        _om = false;
        _newGrid = [];
        requestRing();
        WatchUi.requestUpdate();
    }

    // Standort [lat, lon] fuer die Karte
    function position() as Array? {
        return _hasPos ? [_lat, _lon] : null;
    }

    private function options() as Dictionary {
        return {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };
    }

    private function point(km as Float, dir as Number) as String {
        var b = dir * (2 * Math.PI / DIRS);
        var lat = _lat + km / 111.32 * Math.cos(b);
        var lon = _lon + km / (111.32 * Math.cos(_lat * Math.PI / 180)) * Math.sin(b);
        _req.add([lat, lon]);
        return "&lat_lon=" + lat.format("%.4f") + "," + lon.format("%.4f");
    }

    // ein Ring je Abfrage, damit die Antworten klein bleiben; -1 = nur Standort
    private function requestRing() as Void {
        var url = "https://dataset.api.hub.geosphere.at/v1/timeseries/forecast/nowcast-v1-15min-1km"
            + "?parameters=rr&output_format=geojson";
        _req = [];
        if (_ring <= 0) {
            _req.add([_lat, _lon]);
            url += "&lat_lon=" + _lat.format("%.4f") + "," + _lon.format("%.4f");
        }
        if (_ring >= 0) {
            for (var d = 0; d < DIRS; d++) {
                url += point((_ring + 1) * RING_KM, d);
            }
        }
        Communications.makeWebRequest(url, null, options(), method(:onRing));
    }

    // Antwortpunkte ueber ihre Koordinaten zuordnen, nicht ueber die Reihenfolge:
    // sonst koennten Richtungen vertauscht werden
    private function match(features as Array, points as Array) as Array {
        var k = Math.cos(_lat * Math.PI / 180);
        var out = [];
        for (var i = 0; i < points.size(); i++) {
            var best = features[0];
            var dist = null;
            for (var j = 0; j < features.size(); j++) {
                var c = features[j]["geometry"]["coordinates"] as Array;   // [lon, lat]
                var dy = c[1] - points[i][0];
                var dx = (c[0] - points[i][1]) * k;
                var q = dx * dx + dy * dy;
                if (dist == null || q < dist) {
                    dist = q;
                    best = features[j];
                }
            }
            out.add(best);
        }
        return out;
    }

    function onRing(code as Number, data as Dictionary or String or Null) as Void {
        var offset = _ring == 0 ? 1 : 0;
        if (_ring < 0 && code == 200 && data instanceof Dictionary) {
            var stamps = data["timestamps"] as Array?;
            var features = data["features"] as Array?;
            if (stamps != null && features != null && features.size() > 0 && covered(features)) {
                times = [];
                for (var i = 0; i < stamps.size(); i++) { times.add(parseUtc(stamps[i] as String)); }
                center = values(features[0]);
                source = "GeoSphere";
                stamp();
                status = "";
                warnIfNeeded();
                WatchUi.requestUpdate();
                _ring = 0;
                requestRing();
                return;
            }
        }
        if (_ring >= 0 && code == 200 && data instanceof Dictionary) {
            var stamps = data["timestamps"] as Array?;
            var features = data["features"] as Array?;
            if (stamps != null && features != null && features.size() >= DIRS + offset && covered(features)) {
                features = match(features, _req);
                if (_ring == 0) {
                    _newTimes = [];
                    for (var i = 0; i < stamps.size(); i++) {
                        _newTimes.add(parseUtc(stamps[i] as String));
                    }
                    _newCenter = values(features[0]);
                }
                var ring = [];
                for (var d = 0; d < DIRS; d++) {
                    ring.add(values(features[d + offset]));
                }
                _newGrid.add(ring);
                _ring++;
                if (_ring < RINGS) {
                    requestRing();
                } else {
                    store(_newTimes, _newCenter, _newGrid, "GeoSphere");
                }
                return;
            }
        }
        if (code < 0) {   // keine Verbindung: Fallback waere sinnlos
            fail(code);
            return;
        }
        startOpenMeteo();
    }

    private function fail(code as Number) as Void {
        status = code == -104 ? "Handy nicht verbunden" : "Keine Daten (" + code + ")";
        _again = false;
        done();
    }

    // ausserhalb des Gebiets liefert GeoSphere Fehler oder leere Werte
    private function covered(features as Array) as Boolean {
        for (var i = 0; i < features.size(); i++) {
            var raw = features[i]["properties"]["parameters"]["rr"]["data"] as Array;
            if (raw.size() == 0 || raw[0] == null) { return false; }
        }
        return true;
    }

    // Fallback: Modellvorhersage, wieder ein Ring je Abfrage
    private function startOpenMeteo() as Void {
        if (_lat < 34 || _lat > 72 || _lon < -25 || _lon > 45) {
            status = "Nur in Europa";
            done();
            return;
        }
        _om = true;
        _ring = 0;
        _newGrid = [];
        requestModelRing();
    }

    private function requestModelRing() as Void {
        var lats = "";
        var lons = "";
        if (_ring == 0) {
            lats = _lat.format("%.4f") + ",";
            lons = _lon.format("%.4f") + ",";
        }
        var km = (_ring + 1) * RING_KM;
        for (var d = 0; d < DIRS; d++) {
            var b = d * (2 * Math.PI / DIRS);
            var sep = d == 0 ? "" : ",";
            lats += sep + (_lat + km / 111.32 * Math.cos(b)).format("%.4f");
            lons += sep + (_lon + km / (111.32 * Math.cos(_lat * Math.PI / 180)) * Math.sin(b)).format("%.4f");
        }
        Communications.makeWebRequest(
            "https://api.open-meteo.com/v1/forecast?latitude=" + lats + "&longitude=" + lons
                + "&minutely_15=precipitation&forecast_minutely_15=13&timeformat=unixtime",
            null, options(), method(:onModelRing));
    }

    // Antwort ist bei mehreren Orten eine Liste
    function onModelRing(code as Number, data as Dictionary or String or Null) as Void {
        var list = data as Object?;
        var offset = _ring == 0 ? 1 : 0;
        if (code == 200 && list instanceof Array && list.size() >= DIRS + offset) {
            var ring = [];
            for (var i = 0; i < list.size(); i++) {
                var block = list[i]["minutely_15"];
                var raw = block["precipitation"] as Array;
                var vals = [];
                for (var k = 0; k < raw.size(); k++) {
                    vals.add(raw[k] == null ? 0.0 : raw[k].toFloat());
                }
                if (_ring == 0 && i == 0) {
                    _newTimes = block["time"] as Array;
                    _newCenter = vals;
                }
                if (i >= offset && i < DIRS + offset) { ring.add(vals); }
            }
            _newGrid.add(ring);
            _ring++;
            if (_ring < RINGS) {
                requestModelRing();
            } else {
                store(_newTimes, _newCenter, _newGrid, modelLabel());
            }
            return;
        }
        fail(code);
    }

    // feine Modelle (1-2 km) nur grob in Mitteleuropa und Frankreich
    private function modelLabel() as String {
        var fine = _lat > 43.5 && _lat < 55.5 && _lon > -5 && _lon < 17;
        return fine ? "Open-Meteo" : "Open-Meteo, grob";
    }

    private function values(feature) as Array {
        var raw = feature["properties"]["parameters"]["rr"]["data"] as Array;
        var out = [];
        for (var i = 0; i < raw.size(); i++) {
            out.add(raw[i] == null ? 0.0 : raw[i].toFloat());
        }
        return out;
    }

    // Seite 3: Nowcast -> C-LAEF -> Open-Meteo, nacheinander
    private const GEOSPHERE = "https://dataset.api.hub.geosphere.at/v1/timeseries/forecast/";
    private var _newExtra as Dictionary = {};

    private function here() as String {
        return "?output_format=geojson&lat_lon=" + _lat.format("%.4f") + "," + _lon.format("%.4f");
    }

    private function requestExtra() as Void {
        Communications.makeWebRequest(
            "https://warnungen.zamg.at/wsapp/api/getWarningsForCoords?lang=de&lon=" + _lon.format("%.4f")
                + "&lat=" + _lat.format("%.4f"),
            null, options(), method(:onWarnings));
    }

    // amtliche Warnungen gibt es nur fuer Oesterreich
    function onWarnings(code as Number, data as Dictionary or String or Null) as Void {
        var list = [];
        if (code == 200 && data instanceof Dictionary && data["properties"] != null) {
            var warnings = data["properties"]["warnings"] as Array?;
            if (warnings != null) {
                for (var i = 0; i < warnings.size(); i++) {
                    var p = warnings[i]["properties"];
                    var raw = p == null ? null : p["rawinfo"];
                    if (raw == null || raw["start"] == null || raw["end"] == null) { continue; }
                    list.add([p["warntypid"], p["warnstufeid"],
                        raw["start"].toString().toNumber(), raw["end"].toString().toNumber()]);
                }
            }
        }
        // bei Stoerung die letzten Warnungen behalten (abgelaufene fallen ohnehin weg)
        if (code >= 0 && code != 429 && code < 500) { _warnings = list; }
        WatchUi.requestUpdate();
        requestWeather();
    }

    private function requestWeather() as Void {
        _newExtra = {};
        if (_om) {
            requestModelExtra();
            return;
        }
        Communications.makeWebRequest(
            GEOSPHERE + "nowcast-v1-15min-1km" + here()
                + "&parameters=t2m&parameters=rh2m&parameters=ff&parameters=fx&parameters=dd&parameters=pt",
            null, options(), method(:onNow));
    }

    private function requestModelExtra() as Void {
        Communications.makeWebRequest(
            "https://api.open-meteo.com/v1/forecast",
            {
                "latitude" => _lat.format("%.4f"),
                "longitude" => _lon.format("%.4f"),
                "current" => "temperature_2m,relative_humidity_2m,wind_speed_10m,wind_gusts_10m,"
                    + "wind_direction_10m,visibility,precipitation_probability",
                "hourly" => "weather_code,cape,precipitation_probability",
                "forecast_hours" => 4,
                "wind_speed_unit" => "ms",
                "timeformat" => "unixtime"
            },
            options(), method(:onModelExtra));
    }

    function onModelExtra(code as Number, data as Dictionary or String or Null) as Void {
        if (code != 200 || !(data instanceof Dictionary)) { return; }
        var c = data["current"];
        var hourly = data["hourly"];
        if (c == null || hourly == null) { return; }
        var x = {
            :t => c["temperature_2m"], :rh => c["relative_humidity_2m"],
            :ff => c["wind_speed_10m"], :fx => c["wind_gusts_10m"], :dd => c["wind_direction_10m"],
            :vis => c["visibility"], :prob => c["precipitation_probability"],
            :src => "Open-Meteo",
            :stamps => hourly["time"], :codes => hourly["weather_code"]
        };
        x[:thunder] = thunderFrom(hourly);
        extra = x;
        WatchUi.requestUpdate();
    }

    // Minuten bis zum Gewitter laut Open-Meteo, -1 = keines in 3 Stunden
    private function thunderFrom(hourly) as Number {
        var t = hourly["time"] as Array;
        var now = Time.now().value();
        for (var i = 0; i < t.size(); i++) {
            var ahead = t[i] - now;
            if (ahead < -3600 || ahead > 10800) { continue; }
            var wc = hourly["weather_code"][i];
            var cape = hourly["cape"][i];
            var prob = hourly["precipitation_probability"][i];
            if ((wc != null && wc >= 95) || (cape != null && prob != null && cape >= 1000 && prob >= 30)) {
                return ahead > 0 ? ahead / 60 : 0;
            }
        }
        return -1;
    }

    private function series(data as Dictionary, name as String) as Array {
        return data["features"][0]["properties"]["parameters"][name]["data"] as Array;
    }

    function onNow(code as Number, data as Dictionary or String or Null) as Void {
        // GeoSphere antwortet nicht (z.B. Limit erreicht): alles von Open-Meteo
        if (code != 200 || !(data instanceof Dictionary)) {
            requestModelExtra();
            return;
        }
        var stamps = data["timestamps"] as Array;
        var i = 0;
        var now = Time.now().value();
        while (i < stamps.size() - 1 && parseUtc(stamps[i] as String) <= now) { i++; }
        if (series(data, "t2m")[i] == null) {
            requestModelExtra();
            return;
        }
        _newExtra[:t] = series(data, "t2m")[i];
        _newExtra[:rh] = series(data, "rh2m")[i];
        _newExtra[:ff] = series(data, "ff")[i];
        _newExtra[:fx] = series(data, "fx")[i];
        _newExtra[:dd] = series(data, "dd")[i];
        var at = [];
        for (var k = 0; k < stamps.size(); k++) { at.add(parseUtc(stamps[k] as String)); }
        _newExtra[:stamps] = at;
        _newExtra[:pt] = series(data, "pt");
        _newExtra[:temps] = series(data, "t2m");
        Communications.makeWebRequest(
            GEOSPHERE + "nwp-v2-1h-1km" + here() + "&parameters=cape&parameters=tp"
                + "&start=" + utc(now) + "&end=" + utc(now + 4 * 3600),
            null, options(), method(:onModel));
    }

    // Gewitterhinweis aus C-LAEF: viel Energie (CAPE) und Niederschlag
    function onModel(code as Number, data as Dictionary or String or Null) as Void {
        if (code == 200 && data instanceof Dictionary) {
            var stamps = data["timestamps"] as Array;
            var cape = series(data, "cape");
            var tp = series(data, "tp");
            var now = Time.now().value();
            _newExtra[:thunder] = -1;   // -1 = keines in Sicht
            for (var i = 0; i < stamps.size(); i++) {
                var ahead = parseUtc(stamps[i] as String) - now;
                if (ahead < 0 || ahead > 10800 || cape[i] == null || tp[i] == null) { continue; }
                if (cape[i] >= 1000 && tp[i] >= 0.5) {
                    _newExtra[:thunder] = ahead / 60;
                    break;
                }
            }
        }
        // nur was GeoSphere in diesen Datensaetzen nicht liefert
        Communications.makeWebRequest(
            "https://api.open-meteo.com/v1/forecast",
            {
                "latitude" => _lat.format("%.4f"),
                "longitude" => _lon.format("%.4f"),
                "current" => "visibility,precipitation_probability",
                // Ersatz fuers Gewitter, falls C-LAEF nicht antwortet
                "hourly" => "weather_code,cape,precipitation_probability",
                "forecast_hours" => 4,
                "timeformat" => "unixtime"
            },
            options(), method(:onOpenMeteo));
    }

    function onOpenMeteo(code as Number, data as Dictionary or String or Null) as Void {
        if (code == 200 && data instanceof Dictionary && data["current"] != null) {
            _newExtra[:vis] = data["current"]["visibility"];
            _newExtra[:prob] = data["current"]["precipitation_probability"];
        }
        if (_newExtra[:thunder] == null && code == 200 && data instanceof Dictionary && data["hourly"] != null) {
            _newExtra[:thunder] = thunderFrom(data["hourly"]);
        }
        extra = _newExtra;
        WatchUi.requestUpdate();
    }

    private function utc(epoch as Number) as String {
        var g = Time.Gregorian.utcInfo(new Time.Moment(epoch), Time.FORMAT_SHORT);
        return g.year + "-" + (g.month as Number).format("%02d") + "-" + g.day.format("%02d")
            + "T" + g.hour.format("%02d") + ":00";
    }

    private function store(t as Array, c as Array, g as Array, src as String) as Void {
        times = t;
        center = c;
        grid = g;
        source = src;
        stamp();
        status = "";
        save();
        warnIfNeeded();
        fillRadar();
        done();
        requestExtra();
    }

    private function stamp() as Void {
        var clock = System.getClockTime();
        updated = clock.hour.format("%02d") + ":" + clock.min.format("%02d");
    }

    // letzte Daten merken, damit beim naechsten Start sofort etwas zu sehen ist
    private function save() as Void {
        var last = {
            "at" => Time.now().value(), "lat" => _lat, "lon" => _lon,
            "t" => times, "c" => center, "g" => grid, "s" => source, "u" => updated
        };
        try {
            Application.Storage.setValue("last", last as Dictionary<Application.PropertyKeyType, Application.PropertyValueType>);
        } catch (e) {
            // Speicher voll: dann eben ohne
        }
    }

    // nur verwenden, wenn juenger als 20 Minuten und am selben Ort
    private function restore() as Void {
        var last = Application.Storage.getValue("last") as Dictionary?;
        if (last == null || Time.now().value() - (last["at"] as Number) > 1200) { return; }
        if (far(_lat, _lon, last["lat"] as Double, last["lon"] as Double)) { return; }
        times = last["t"] as Array;
        center = last["c"] as Array;
        grid = last["g"] as Array;
        source = last["s"] as String;
        updated = last["u"] as String;
        status = "";
        WatchUi.requestUpdate();
    }

    // Grundraster ins Radar uebernehmen, Zwischenpunkte nachladen
    private function fillRadar() as Void {
        if (grid.size() < RINGS || times.size() == 0) { return; }
        // alte Werte behalten, solange Zeitachse und Standort gleich sind
        if (cells.size() == 0 || times[0] != _cellTime || far(_lat, _lon, _cellLat, _cellLon)) {
            cells = [];
            for (var i = 0; i < R_KM.size(); i++) {
                var ring = new [R_DIRS[i]];
                cells.add(ring);
            }
            _cellTime = times[0];
            _cellLat = _lat;
            _cellLon = _lon;
        }
        for (var i = 0; i < RINGS; i++) {
            var target = BASE_RING[i];
            for (var k = 0; k < DIRS; k++) {
                cells[target][k * R_DIRS[target] / DIRS] = grid[i][k];
            }
        }
        _queue = [];
        for (var i = 0; i < 7; i++) {
            var base = BASE_RING.indexOf(i) >= 0;
            var every = R_DIRS[i] / DIRS;
            for (var k = 0; k < R_DIRS[i]; k++) {
                if (!(base && k % every == 0) && cells[i][k] == null) { _queue.add([i, k]); }
            }
        }
        if (wide) { queueWide(); }
        nextDetail();
    }

    private function queueWide() as Void {
        for (var i = 7; i < R_KM.size(); i++) {
            for (var k = 0; k < R_DIRS[i]; k++) {
                if (cells[i][k] == null) { _queue.add([i, k]); }
            }
        }
    }

    // weite Punkte erst abfragen, wenn der 50-km-Radius gewaehlt ist
    function setWide(on as Boolean) as Void {
        if (on == wide) { return; }
        wide = on;
        if (cells.size() == 0) { return; }
        if (on) {
            queueWide();
            nextDetail();
        } else {
            var keep = [];
            for (var i = 0; i < _queue.size(); i++) {
                if (_queue[i][0] < 7) { keep.add(_queue[i]); }
            }
            _queue = keep;
        }
    }

    function loading() as Boolean {
        return _queue.size() > 0 || _detailSince != 0;
    }

    private function cellLat(p as Array) as Float {
        var b = p[1] * 2 * Math.PI / R_DIRS[p[0]];
        return (_lat + R_KM[p[0]] / 111.32 * Math.cos(b)).toFloat();
    }

    private function cellLon(p as Array) as Float {
        var b = p[1] * 2 * Math.PI / R_DIRS[p[0]];
        return (_lon + R_KM[p[0]] / (111.32 * Math.cos(_lat * Math.PI / 180)) * Math.sin(b)).toFloat();
    }

    private function nextDetail() as Void {
        var now = Time.now().value();
        if (_queue.size() == 0 || (_detailSince != 0 && now - _detailSince < 60)) { return; }
        var n = _queue.size() < CHUNK ? _queue.size() : CHUNK;
        _chunk = _queue.slice(0, n);
        _queue = _queue.slice(n, null);
        _detailSince = now;
        var lats = "";
        var lons = "";
        var points = "";
        _detailReq = [];
        for (var i = 0; i < n; i++) {
            _detailReq.add([cellLat(_chunk[i]), cellLon(_chunk[i])]);
            var lat = _detailReq[i][0].format("%.4f");
            var lon = _detailReq[i][1].format("%.4f");
            var sep = i == 0 ? "" : ",";
            lats += sep + lat;
            lons += sep + lon;
            points += "&lat_lon=" + lat + "," + lon;
        }
        if (_om) {
            // mindestens zwei Orte, sonst ist die Antwort keine Liste
            if (n == 1) {
                lats += "," + lats;
                lons += "," + lons;
            }
            Communications.makeWebRequest(
                "https://api.open-meteo.com/v1/forecast?latitude=" + lats + "&longitude=" + lons
                    + "&minutely_15=precipitation&forecast_minutely_15=13&timeformat=unixtime",
                null, options(), method(:onDetail));
        } else {
            Communications.makeWebRequest(
                "https://dataset.api.hub.geosphere.at/v1/timeseries/forecast/nowcast-v1-15min-1km"
                    + "?parameters=rr&output_format=geojson" + points,
                null, options(), method(:onDetail));
        }
    }

    function onDetail(code as Number, data as Dictionary or String or Null) as Void {
        _detailSince = 0;
        if (cells.size() == 0) { return; }
        var any = data as Object?;
        if (code == 200) {
            if (any instanceof Array) {
                for (var i = 0; i < _chunk.size() && i < any.size(); i++) {
                    var raw = any[i]["minutely_15"]["precipitation"] as Array;
                    setCell(_chunk[i], raw);
                }
            } else if (any instanceof Dictionary && any["features"] != null) {
                var features = any["features"] as Array;
                if (features.size() > 0) { features = match(features, _detailReq); }
                for (var i = 0; i < _chunk.size() && i < features.size(); i++) {
                    setCell(_chunk[i], features[i]["properties"]["parameters"]["rr"]["data"] as Array);
                }
            }
        }
        // ein fehlgeschlagener Block (z.B. Rand des Gebiets) haelt den Rest nicht auf
        nextDetail();
        WatchUi.requestUpdate();
    }

    private function setCell(p as Array, raw as Array) as Void {
        var vals = [];
        for (var i = 0; i < raw.size(); i++) {
            vals.add(raw[i] == null ? 0.0 : raw[i].toFloat());
        }
        cells[p[0]][p[1]] = vals;
    }

    private function done() as Void {
        _busySince = 0;
        WatchUi.requestUpdate();
        if (_again) { load(); }
    }

    // "2026-12-27T08:30+00:00" (UTC) -> Unix-Sekunden
    private function parseUtc(s as String) as Number {
        return Time.Gregorian.moment({
            :year => s.substring(0, 4).toNumber(),
            :month => s.substring(5, 7).toNumber(),
            :day => s.substring(8, 10).toNumber(),
            :hour => s.substring(11, 13).toNumber(),
            :minute => s.substring(14, 16).toNumber()
        }).value();
    }

    // erstes noch nicht abgelaufenes Intervall
    function firstSlot() as Number {
        var now = Time.now().value();
        var i = 0;
        while (i < times.size() && times[i] <= now) { i++; }
        return i;
    }

    // Wenn es gerade regnet: [Beginn, Ende] der naechsten Pause ab 30 min
    // in Unix-Sekunden, Ende -1 = bis zum Ende der Vorhersage, Beginn -1 = keine.
    // null, wenn es nicht regnet.
    function dryWindow() as Array? {
        var first = firstSlot();
        var n = center.size() < times.size() ? center.size() : times.size();
        if (first >= n || center[first] < WET) { return null; }
        for (var i = first + 1; i < n; i++) {
            if (center[i] >= WET || (i + 1 < n && center[i + 1] >= WET)) { continue; }
            var k = i;
            while (k < n && center[k] < WET) { k++; }
            return [times[i] - 900, k < n ? times[k] - 900 : -1];
        }
        return [-1, -1];
    }

    function dryText() as String? {
        var w = dryWindow();
        if (w == null) { return null; }
        if (w[0] < 0) { return "3 h keine Pause"; }
        return w[1] < 0 ? "Trocken ab " + clockText(w[0]) : "Trocken " + clockText(w[0]) + "-" + clockText(w[1]);
    }

    private function clockText(epoch) as String {
        var g = Time.Gregorian.info(new Time.Moment(epoch), Time.FORMAT_SHORT);
        return g.hour.format("%02d") + ":" + g.min.format("%02d");
    }

    private function onset(vals as Array) as Number? {
        for (var i = firstSlot(); i < vals.size() && i < times.size(); i++) {
            if (vals[i] >= WET) { return i; }
        }
        return null;
    }

    private function minutesTo(epoch) as Number {
        var m = (epoch - Time.now().value()) / 60;
        return m > 0 ? m.toNumber() : 0;
    }

    // Regen laut Vorhersage direkt am Standort: Minuten bis Beginn
    function minutesUntilRain() as Number? {
        var i = onset(center);
        return i == null ? null : minutesTo(times[i] - 900);
    }

    // Front: je Richtung Regenbeginn ueber die Entfernung als Gerade anpassen
    // (wie in check_weather.py). Liefert {:dir, :min, :speed} oder null.
    function front() as Dictionary? {
        if (grid.size() < RINGS) { return null; }
        var now = Time.now().value();
        var best = null;
        var bestEta = 0.0;
        for (var d = 0; d < DIRS; d++) {
            var xs = [];
            var ys = [];
            for (var r = 0; r < RINGS; r++) {
                var i = onset(grid[r][d] as Array);
                if (i != null) {
                    xs.add((r + 1) * RING_KM);
                    ys.add((times[i] - now).toFloat());   // Sekunden ab jetzt
                }
            }
            var n = xs.size();
            if (n < 3) { continue; }
            var sx = 0.0; var sy = 0.0; var sxy = 0.0; var sxx = 0.0;
            for (var k = 0; k < n; k++) {
                sx += xs[k]; sy += ys[k]; sxy += xs[k] * ys[k]; sxx += xs[k] * xs[k];
            }
            var a = (n * sxy - sx * sy) / (n * sxx - sx * sx);   // Sekunden je km
            if (a >= 0) { continue; }           // aussen muss es zuerst regnen
            var speed = -3600.0 / a;
            if (speed < 10 || speed > 120) { continue; }
            var eta = (sy - a * sx) / n;
            if (eta < -300 || eta > 10800) { continue; }
            var fits = true;
            for (var k = 0; k < n; k++) {
                if ((ys[k] - (a * xs[k] + eta)).abs() > 2400) { fits = false; }
            }
            if (fits && (best == null || eta < bestEta)) {
                bestEta = eta;
                best = { :dir => d, :min => eta > 0 ? (eta / 60).toNumber() : 0, :speed => speed.toNumber() };
            }
        }
        return best;
    }

    // staerkstes 15-Minuten-Intervall in der ersten Stunde ab Regenbeginn
    private function peak(vals as Array) as Float {
        var i = onset(vals);
        var max = 0.0;
        if (i == null) { return max; }
        for (var k = i; k < i + 4 && k < vals.size(); k++) {
            if (vals[k] > max) { max = vals[k]; }
        }
        return max;
    }

    // 0 Regen, 1 Schnee, 2 Schneeregen, 3 gefrierender Regen
    function kindAt(epoch as Number) as Number {
        var x = extra;
        if (x == null) { return 0; }
        var temp = x[:t];
        var stamps = x[:stamps] as Array?;
        if (stamps != null) {
            var i = 0;
            while (i < stamps.size() - 1 && stamps[i] < epoch) { i++; }
            var pt = x[:pt] as Array?;
            if (pt != null && i < pt.size() && pt[i] != null) {
                var p = pt[i].toNumber();
                if (p == 1) { return 0; }
                if (p == 3) { return 3; }
                if (p == 5) { return 1; }
                if (p == 7) { return 2; }
            }
            var codes = x[:codes] as Array?;
            if (codes != null && i < codes.size() && codes[i] != null) {
                var c = codes[i].toNumber();
                if (c == 56 || c == 57 || c == 66 || c == 67) { return 3; }
                if ((c >= 71 && c <= 77) || c == 85 || c == 86) { return 1; }
            }
            var temps = x[:temps] as Array?;
            if (temps != null && i < temps.size() && temps[i] != null) { temp = temps[i]; }
        }
        return temp != null && temp <= 1.0 ? 1 : 0;
    }

    // Art und Staerke (mm je 15 min, gleiche Stufen wie die Farben)
    private function precipName(v as Float, kind as Number) as String {
        if (kind == 3) { return "Gefrierender Regen"; }
        if (kind == 2) { return "Schneeregen"; }
        if (kind == 1) {
            if (v < 1.0) { return "Leichter Schneefall"; }
            return v < 2.5 ? "Schneefall" : "Starker Schneefall";
        }
        if (v < 0.2) { return "Niesel"; }
        if (v < 1.0) { return "Leichter Regen"; }
        return v < 2.5 ? "Regen" : "Starkregen";
    }

    // Staerke am Standort, sonst aus der Richtung, aus der die Front kommt
    function rainName(front as Dictionary?) as String {
        var max = peak(center);
        var i = onset(center);
        var epoch = i != null ? times[i] : Time.now().value();
        if (i == null && front != null) { epoch += (front[:min] as Number) * 60; }
        if (max < WET && front != null) {
            for (var r = 0; r < grid.size(); r++) {
                var p = peak(grid[r][front[:dir]] as Array);
                if (p > max) { max = p; }
            }
        }
        // Art noch unbekannt: nicht voreilig "Regen" schreiben
        if (extra == null) { return "Niederschlag"; }
        return precipName(max, kindAt(epoch));
    }

    private function freezingSoon() as Boolean {
        var x = extra;
        if (x == null) { return false; }
        var stamps = x[:stamps] as Array?;
        if (stamps == null) { return false; }
        var now = Time.now().value();
        for (var i = 0; i < stamps.size(); i++) {
            if (stamps[i] >= now && stamps[i] <= now + 10800 && kindAt(stamps[i]) == 3) { return true; }
        }
        return false;
    }

    private function warnName(type) as String {
        var names = ["Sturm", "Regen", "Schnee", "Glatteis", "Gewitter", "Hitze", "Kälte"];
        return type >= 1 && type <= 7 ? names[type - 1] : "Unwetter";
    }

    // gefuehlte Temperatur nach der Windchill-Formel, ff in m/s
    private function windChill(t, ff) as Float? {
        if (t == null || ff == null || t > 10 || ff * 3.6 < 5) { return null; }
        var v = Math.pow(ff * 3.6, 0.16);
        return (13.12 + 0.6215 * t - 11.37 * v + 0.3965 * t * v).toFloat();
    }

    // Zeile fuer Seite 1: {:text, :level} oder null, wenn nichts zutrifft
    function warning() as Dictionary? {
        var now = Time.now().value();
        var best = null;
        var rank = 0;
        var count = 0;
        var official = [];   // amtlich gemeldete Arten
        for (var i = 0; i < _warnings.size(); i++) {
            var w = _warnings[i] as Array;
            if (w[3] < now || w[2] > now + 86400) { continue; }
            count++;
            official.add(w[0]);
            var score = (w[2] <= now ? 10 : 0) + w[1];   // laufende vor kommenden
            if (score > rank) { rank = score; best = w; }
        }
        var out = null;
        if (best != null) {
            var label = "Warnung: " + warnName(best[0]);
            if (best[2] > now) {
                var g = Time.Gregorian.info(new Time.Moment(best[2]), Time.FORMAT_SHORT);
                var today = Time.Gregorian.info(Time.now(), Time.FORMAT_SHORT);
                var day = g.day == today.day ? " ab " : " morgen ";
                label = warnName(best[0]) + day + g.hour.format("%02d") + ":" + g.min.format("%02d");
            }
            out = { :text => label, :level => best[1] };
        }
        // Glatteis sofort melden, auch wenn (noch) keine Warnung vorliegt
        if (official.indexOf(4) < 0 && freezingSoon()) {
            count++;
            if (out == null) { out = { :text => "Glatteis möglich", :level => 2 }; }
        }
        // Hinweise aus den Modelldaten, auch in Oesterreich: die amtlichen
        // Warnungen gelten nicht im Hochgebirge
        var x = extra;
        if (x != null) {
            var hints = [];   // [art, text, stufe]
            if (x[:thunder] != null && x[:thunder] >= 0) { hints.add([5, "Gewitter möglich", 2]); }
            if (x[:fx] != null && x[:fx] >= 17) {   // Boeen ab ca. 60 km/h
                hints.add([1, "Sturm möglich", x[:fx] >= 25 ? 2 : 1]);
            }
            var heavy = peak(center);
            if (heavy >= 2.5) {
                var i = onset(center) as Number;
                var snow = kindAt(times[i]) == 1;
                hints.add([snow ? 3 : 2, snow ? "Starker Schneefall" : "Starkregen möglich", 2]);
            }
            var chill = windChill(x[:t], x[:ff]);
            if (chill != null && chill <= -15) {
                hints.add([7, "Kälte " + chill.format("%.0f") + "° gefühlt", chill <= -25 ? 2 : 1]);
            }
            for (var i = 0; i < hints.size(); i++) {
                if (official.indexOf(hints[i][0]) >= 0) { continue; }   // schon amtlich
                count++;
                if (out == null) { out = { :text => hints[i][1], :level => hints[i][2] }; }
            }
        }
        if (out != null && count > 1) { out[:text] = out[:text] + " +" + (count - 1); }
        return out;
    }

    // naechster Punkt, an dem es gerade regnet: {:dir, :km} oder null
    function nearestRain() as Dictionary? {
        var i = firstSlot();
        for (var r = 0; r < grid.size(); r++) {
            var found = null;
            var max = 0.0;
            for (var d = 0; d < DIRS; d++) {
                var vals = grid[r][d] as Array;
                if (i < vals.size() && vals[i] >= WET && vals[i] > max) {
                    max = vals[i];
                    found = d;
                }
            }
            if (found != null) { return { :dir => found, :km => ((r + 1) * RING_KM).toNumber() }; }
        }
        return null;
    }

    private function warnIfNeeded() as Void {
        var m = minutesUntilRain();
        if (m == null) {
            var f = front();
            if (f != null) { m = f[:min] as Number; }
        }
        var soon = m != null && m <= WARN_MIN;
        if (soon && !_warned && (Attention has :vibrate)) {
            Attention.vibrate([
                new Attention.VibeProfile(100, 600),
                new Attention.VibeProfile(0, 300),
                new Attention.VibeProfile(100, 600)
            ]);
        }
        _warned = soon;
    }
}

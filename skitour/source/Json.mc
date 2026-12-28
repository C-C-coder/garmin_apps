import Toybox.Lang;

// raw.githubusercontent.com liefert text/plain, die Uhr lehnt das als JSON ab (-400).
// Darum als Text laden und hier selbst zerlegen.
class Json {
    private var _s as String;
    private var _c as Array;
    private var _n as Number;
    private var _i as Number = 0;

    function initialize(s as String) {
        _s = s;
        _c = s.toCharArray();
        _n = _c.size();
    }

    // Antwort einer Anfrage als Dictionary, sonst null
    static function object(data) as Dictionary? {
        if (data instanceof Dictionary) { return data; }
        if (!(data instanceof String) || data.length() < 2 || !data.substring(0, 1).equals("{")
            || !data.substring(data.length() - 1, data.length()).equals("}")) { return null; }
        var v = new Json(data).value();
        return v instanceof Dictionary ? v : null;
    }

    // Gelaende-Kachel {"s":"...","h":[...]}: der lange String ohne Zeichen-Schleife
    static function tile(data) as Dictionary? {
        if (data instanceof Dictionary) { return data; }
        if (!(data instanceof String)) { return null; }
        var i = data.find("\"s\":\"");
        var j = data.find("\",\"h\":[");
        if (i == null || j == null) { return null; }
        var rest = data.substring(i + 5, j) as String;
        var s = "";
        var k = rest.find("\\");
        while (k != null) {
            s += rest.substring(0, k) + "\\";
            rest = rest.substring(k + 2, rest.length()) as String;
            k = rest.find("\\");
        }
        s += rest;
        var h = new Json(data.substring(j + 6, data.length() - 1) as String).value();
        if (s.length() != 4096 || !(h instanceof Array) || h.size() != 64) { return null; }
        return { "s" => s, "h" => h };
    }

    private function peek() as Char {
        while (_i < _n) {
            var c = _c[_i] as Char;
            if (c != ' ' && c != '\n' && c != ',' && c != ':') { return c; }
            _i++;
        }
        return '!';
    }

    function value() {
        var c = peek();
        if (c == '{') {
            _i++;
            var d = {};
            while (peek() != '}' && peek() != '!') {
                var key = string();
                d.put(key, value());
            }
            _i++;
            return d;
        }
        if (c == '[') {
            _i++;
            var a = [];
            while (peek() != ']' && peek() != '!') { a.add(value()); }
            _i++;
            return a;
        }
        if (c == '"') { return string(); }
        var start = _i;
        while (_i < _n) {
            var e = _c[_i] as Char;
            if (e == ',' || e == ']' || e == '}') { break; }
            _i++;
        }
        var word = _s.substring(start, _i) as String;
        if (word.equals("true")) { return true; }
        if (word.equals("false")) { return false; }
        return word.toNumber();
    }

    private function string() as String {
        _i++;
        var out = "";
        var start = _i;
        while (_i < _n && (_c[_i] as Char) != '"') {
            if ((_c[_i] as Char) == '\\' && _i + 1 < _n) {
                out += _s.substring(start, _i);
                var e = _c[_i + 1] as Char;
                if (e == 'n') { out += "\n"; }
                else if (e == 'u') { out += " "; _i += 4; }
                else if (e == 't' || e == 'r') { out += " "; }
                else { out += e.toString(); }
                _i += 2;
                start = _i;
            } else {
                _i++;
            }
        }
        out += _s.substring(start, _i);
        _i++;
        return out;
    }
}

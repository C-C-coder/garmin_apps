import Toybox.Lang;
import Toybox.Math;

// Entfernung und Richtung; auf Gruppengroesse reicht die ebene Naeherung
module Geo {
    const M = 111320.0;

    // [Meter nach Osten, Meter nach Norden] von a nach b
    function offset(aLat as Double, aLon as Double, bLat as Double, bLon as Double) as Array<Double> {
        var dLon = bLon - aLon;
        if (dLon > 180) { dLon -= 360; }
        if (dLon < -180) { dLon += 360; }
        return [dLon * M * Math.cos(aLat * Math.PI / 180), (bLat - aLat) * M];
    }

    function distance(aLat as Double, aLon as Double, bLat as Double, bLon as Double) as Double {
        var o = offset(aLat, aLon, bLat, bLon);
        return Math.sqrt(o[0] * o[0] + o[1] * o[1]);
    }

    // 0 = Norden, im Uhrzeigersinn, Bogenmass
    function bearing(aLat as Double, aLon as Double, bLat as Double, bLon as Double) as Float {
        var o = offset(aLat, aLon, bLat, bLon);
        return Math.atan2(o[0], o[1]).toFloat();
    }

    function text(m as Double) as String {
        if (m < 1000) { return m.toNumber() + " m"; }
        return (m / 1000).format("%.1f") + " km";
    }

    function age(s as Number) as String {
        if (s < 90) { return "vor " + s + " s"; }
        if (s < 5400) { return "vor " + (s / 60) + " min"; }
        return "vor " + (s / 3600) + " h";
    }
}

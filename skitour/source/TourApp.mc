import Toybox.Activity;
import Toybox.ActivityRecording;
import Toybox.Application;
import Toybox.Attention;
import Toybox.Lang;
import Toybox.Position;
import Toybox.WatchUi;

class TourApp extends Application.AppBase {
    var data as TourData?;
    var lat as Double?;
    var lon as Double?;
    var heading as Float = 0.0;
    var session as ActivityRecording.Session?;
    private var _warned as Dictionary = {};

    function initialize() { AppBase.initialize(); }

    function onStart(state) as Void {
        Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:onPosition));
    }

    function onStop(state) as Void {
        stopRecording();
        Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPosition));
    }

    function onSettingsChanged() as Void {
        if (data != null) { data.load(); }
        _warned = {};
        WatchUi.requestUpdate();
    }

    function getInitialView() {
        data = new TourData();
        var view = new TourView(self);
        return [view, new TourDelegate(self, view)];
    }

    function onPosition(info as Position.Info) as Void {
        if (info.position == null) { return; }
        var d = info.position.toDegrees();
        lat = d[0];
        lon = d[1];
        if (info.heading != null) { heading = info.heading; }
        warn();
        WatchUi.requestUpdate();
    }

    // Vibration einmal je Stelle, ab 100 m Abstand
    private function warn() as Void {
        if (data == null || !data.valid || data.demo) { return; }
        var alarm = false;
        for (var i = 0; i < data.spots.size(); i++) {
            var s = data.spots[i];
            if (_warned[i] == null && TourData.vector(lat, lon, s[0], s[1])[0] < 100) {
                _warned[i] = true;
                alarm = true;
            }
        }
        if (alarm && Attention has :vibrate) {
            Attention.vibrate([new Attention.VibeProfile(100, 700), new Attention.VibeProfile(0, 300), new Attention.VibeProfile(100, 700)]);
        }
    }

    function toggleDemo() as Void {
        data.forceDemo = !data.forceDemo;
        onSettingsChanged();
    }

    function toggleRecording() as Void {
        if (session == null) {
            session = ActivityRecording.createSession({ :name => "Skitour", :sport => Activity.SPORT_ALPINE_SKIING, :subSport => Activity.SUB_SPORT_BACKCOUNTRY });
            session.start();
        } else {
            stopRecording();
        }
        WatchUi.requestUpdate();
    }

    function stopRecording() as Void {
        if (session != null) {
            session.stop();
            session.save();
            session = null;
        }
    }
}

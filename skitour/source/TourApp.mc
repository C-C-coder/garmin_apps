import Toybox.Activity;
import Toybox.ActivityRecording;
import Toybox.Application;
import Toybox.Lang;
import Toybox.Position;
import Toybox.WatchUi;

class TourApp extends Application.AppBase {
    var data as TourData?;
    var altitude as Float?;
    var session as ActivityRecording.Session?;

    function initialize() { AppBase.initialize(); }

    function onStart(state) as Void {
        Position.enableLocationEvents(Position.LOCATION_CONTINUOUS, method(:onPosition));
    }

    function onStop(state) as Void {
        stopRecording();
        Position.enableLocationEvents(Position.LOCATION_DISABLE, method(:onPosition));
    }

    function getInitialView() {
        data = new TourData();
        var view = new TourView(self);
        return [view, new TourDelegate(self, view)];
    }

    function onPosition(info as Position.Info) as Void {
        if (info.position == null) { return; }
        altitude = info.altitude;
        var d = info.position.toDegrees();
        data.position(d[0], d[1]);
        WatchUi.requestUpdate();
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

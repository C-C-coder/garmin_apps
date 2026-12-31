import Toybox.Application;
import Toybox.Background;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.WatchUi;

(:background)
class FieldApp extends Application.AppBase {
    function initialize() { AppBase.initialize(); }

    function getInitialView() {
        // alle 5 Minuten im Hintergrund laden (kuerzer erlaubt Garmin nicht)
        Background.registerForTemporalEvent(new Time.Duration(300));
        return [new FieldView()];
    }

    function getServiceDelegate() {
        return [new FieldService()];
    }

    function onBackgroundData(data as Application.PersistableType) as Void {
        // nach dem sofortigen ersten Abruf wieder im 5-Minuten-Takt
        Background.registerForTemporalEvent(new Time.Duration(300));
        if (data != null) {
            Application.Storage.setValue("rain", data as Dictionary<Application.PropertyKeyType, Application.PropertyValueType>);
        }
        WatchUi.requestUpdate();
    }
}

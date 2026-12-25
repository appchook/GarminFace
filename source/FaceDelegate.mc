import Toybox.Lang;
import Toybox.WatchUi;

class FaceDelegate extends WatchUi.WatchFaceDelegate {
    private var _view;

    function initialize(view) {
        WatchFaceDelegate.initialize();
        _view = view;
    }

    function onPress(clickEvent as WatchUi.ClickEvent) as Boolean {
        var xy = clickEvent.getCoordinates();
        return _view.onFaceTap(xy[0], xy[1]);
    }
}
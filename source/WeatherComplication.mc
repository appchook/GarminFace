import Toybox.Complications;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Time;
import Toybox.WatchUi;

// Reads the "Gil Weather data" complication published by the weather app:
//   1|<updated>|<interval_end>|<wmo>|<temp_c>|<precip_pct>|<rain_mm>|<uv>      ("-" = unavailable)
class WeatherComplication {

    private const LABEL = "Gil Weather data";
    private const MAX_AGE = 2 * 3600;      // seconds; data older than this counts as "no data"

    // parsed values (null = unavailable)
    var temp = null;       // Float, degrees C
    var rainPct = null;    // Number, 0..100
    var rainMm = null;     // Number 0..9.9
    var uv = null;         // Number
    var wmo = null;        // Number, WMO weather code

    private var _id = null;
    private var _registered = false;
    private var _updated = null;           // Number, Unix time of the fetch
    private var _changed = false;

    function initialize() {
        connect();
    }

    // Call about once a minute: connects if the weather app was not found earlier.
    function refresh() as Void {
        if (_id == null) {
            connect();
        }
    }

    // true once after the complication changed, so the face can redraw straight away
    function takeChanged() as Boolean {
        var c = _changed;
        _changed = false;
        return c;
    }

    function isFresh() as Boolean {
        return _updated != null && (Time.now().value() - _updated) <= MAX_AGE;
    }

    // Icon category used by FaceView.loadWeatherIcon():
    // 0 clear, 1 partly cloudy, 2 cloudy, 3 rain, 4 snow/ice, 5 storm, 6 fog/haze
    function category() as Number {
        var w = wmo;
        if (w == null) { return 1; }
        if (w <= 1) { return 0; }                                        // 0 clear, 1 mainly clear
        if (w == 2) { return 1; }                                        // partly cloudy
        if (w == 3) { return 2; }                                        // overcast
        if (w == 45 || w == 48) { return 6; }                            // fog
        if (w == 56 || w == 57 || w == 66 || w == 67) { return 4; }      // freezing drizzle / rain
        if (w >= 51 && w <= 65) { return 3; }                            // drizzle, rain
        if (w >= 71 && w <= 77) { return 4; }                            // snow
        if (w >= 80 && w <= 82) { return 3; }                            // rain showers
        if (w == 85 || w == 86) { return 4; }                            // snow showers
        if (w >= 95) { return 5; }                                       // thunderstorm (95, 96, 99)
        return 1;
    }

    // called by the system whenever the complication value changes
    function onChanged(id as Complications.Id) as Void {
        read();
        _changed = true;
        WatchUi.requestUpdate();
    }

    // open the app that publishes this complication (called from a long-press)
    function launch() as Boolean {
        if (_id == null) {
            return false;
        }
        try {
            Complications.exitTo(_id);
            return true;
        } catch (ex) {
            return false;
        }
    }

    // ------------------------------------------------------------------

    private function connect() as Void {
        _id = findId();
        if (_id == null) {
            return;
        }
        if (!_registered) {
            Complications.registerComplicationChangeCallback(method(:onChanged));
            _registered = true;
        }
        Complications.subscribeToUpdates(_id);
        read();
    }

    private function findId() {
        var it = Complications.getComplications();
        var c = it.next();
        while (c != null) {
            if (LABEL.equals(c.longLabel)) {
                return c.complicationId;
            }
            c = it.next();
        }
        return null;
    }

    private function read() as Void {
        try {
            var c = Complications.getComplication(_id);
            parse(c.value);
        } catch (ex) {
            // complication is gone (weather app uninstalled?): forget it, refresh() will look again
            _id = null;
            parse(null);
        }
    }

    private function parse(value) as Void {
        temp = null;
        rainPct = null;
        rainMm = null;
        uv = null;
        wmo = null;
        _updated = null;
        if (!(value instanceof String)) {
            return;
        }
        var f = fields(value);
        if (f.size() < 8 || !f[0].equals("1")) {          // unknown format version: ignore
            return;
        }
        _updated = toInt(f[1]);
        wmo = toInt(f[3]);
        temp = toFloat(f[4]);
        var pct = toFloat(f[5]);
        rainPct = (pct != null) ? Math.round(pct).toNumber() : null;
        rainMm = toFloat(f[6]);
        var u = toFloat(f[7]);
        uv = (u != null) ? Math.round(u).toNumber() : null;
    }

    // Monkey C has no String.split()
    private function fields(s as String) as Array<String> {
        var out = [] as Array<String>;
        var rest = s;
        var i = rest.find("|");
        while (i != null) {
            out.add(rest.substring(0, i));
            rest = rest.substring(i + 1, rest.length());
            i = rest.find("|");
        }
        out.add(rest);
        return out;
    }

    private function toInt(s as String) as Number or Null {
        return s.equals("-") ? null : s.toNumber();
    }

    private function toFloat(s as String) as Float or Null {
        return s.equals("-") ? null : s.toFloat();
    }
}
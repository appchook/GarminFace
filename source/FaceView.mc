import Toybox.Activity;
import Toybox.ActivityMonitor;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.SensorHistory;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.Weather;
import Toybox.WatchUi;

// "A - Instrument" for the Fenix 8 AMOLED 47/51 mm (454x454).
// All icons are pre-rendered PNG bitmaps loaded once (weather icon: once a minute),
// so each frame only blits bitmaps, draws a few arcs/rectangles and text.
class FaceView extends WatchUi.WatchFace {

    const C_TRACK = 0x222222;
    const C_DATE  = 0xAAAAAA; // light orange: 0xFF9D8A;
    const C_REC   = 0xFF9F1C;
    const C_HR    = 0xFF4D6D;
    const C_BB    = 0x4DA3FF;
    const C_SECS  = 0x00E5FF;
    const C_STEPS = 0x83FF73;
    const C_BATT  = 0xFFFFFF;

    // Vector-font :size renders ~0.53x its value as digit height (measured in the simulator:
    // size 92 -> 48 px). Tune this one number if text comes out too big/small on the watch.
    const CAP_K = 0.53;

    private var _sleeping = false;
    private var _s = 1.0;
    private var _cx = 227;
    private var _cy = 227;
    private var _lastMin = -1;

    // cached data (refreshed once a minute)
    private var _temp = null;
    private var _rain = null;
    private var _uv = null;
    private var _bb = null;
    private var _rec = null;
    private var _cat = 1;        // weather icon category (see weatherCategory)
    private var _night = false;  // after sunset / before sunrise
    private var _hist as Array<Number> = [0, 0, 0, 0, 0, 0];

    // bitmaps (loaded once)
    private var _icBtOn;    private var _icBtOff;
    private var _icAlarmOn; private var _icAlarmOff;
    private var _icDndOn;   private var _icDndOff;
    private var _icBell;    private var _icDrop;   private var _icUv;
    private var _icHeart;   private var _icBolt;   private var _icFeet;
    private var _icBatt;    private var _icBattLow;
    private var _wxIcon;    // current weather bitmap

    private var _fTime;
    private var _fSec;
    private var _fDateB;
    private var _fDateR;
    private var _fWx;
    private var _fNotiCnt;
    private var _fGauge;
    private var _fSteps;
    private var _fBatt;
    private var _fTimeOutline;   // outlined twin of _fTime (always-on display)
    private var _fTimeHatch;

    function initialize() {
        WatchFace.initialize();
    }

    function onLayout(dc as Dc) as Void {
        _s = dc.getWidth() / 454.0;
        _cx = dc.getWidth() / 2;
        _cy = dc.getHeight() / 2;

        // sizes are digit/cap heights in design px (454 grid)
        _fTime  = WatchUi.loadResource(Rez.Fonts.TimeFont);   // Russo One digits, 76 px tall (bitmap font)
        _fSec   = WatchUi.loadResource(Rez.Fonts.SecFont);    // same face, 26 px tall
        _fTimeOutline = WatchUi.loadResource(Rez.Fonts.TimeFontOutline);
        _fTimeHatch = WatchUi.loadResource(Rez.Fonts.TimeFontHatch);
        _fDateB = mkFont(24, true);
        _fDateR = mkFont(28, true);
        _fWx    = mkFont(22, true);
        _fNotiCnt = mkFont(28, true);
        _fGauge = mkFont(24, true);
        _fSteps = mkFont(24, true);
        _fBatt  = mkFont(22, true);

        _icBtOn     = WatchUi.loadResource(Rez.Drawables.BtOn);
        _icBtOff    = WatchUi.loadResource(Rez.Drawables.BtOff);
        _icAlarmOn  = WatchUi.loadResource(Rez.Drawables.AlarmOn);
        _icAlarmOff = WatchUi.loadResource(Rez.Drawables.AlarmOff);
        _icDndOn    = WatchUi.loadResource(Rez.Drawables.DndOn);
        _icDndOff   = WatchUi.loadResource(Rez.Drawables.DndOff);
        _icBell     = WatchUi.loadResource(Rez.Drawables.Bell);
        _icDrop     = WatchUi.loadResource(Rez.Drawables.Drop);
        _icUv       = WatchUi.loadResource(Rez.Drawables.UvSun);
        _icHeart    = WatchUi.loadResource(Rez.Drawables.Heart);
        _icBolt     = WatchUi.loadResource(Rez.Drawables.Bolt);
        _icFeet     = WatchUi.loadResource(Rez.Drawables.Feet);
        _icBatt     = WatchUi.loadResource(Rez.Drawables.BattFrame);
        _icBattLow  = WatchUi.loadResource(Rez.Drawables.BattFrameLow);
    }

    function onEnterSleep() as Void {
        _sleeping = true;
        WatchUi.requestUpdate();
    }

    function onExitSleep() as Void {
        _sleeping = false;
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Dc) as Void {
        if (dc has :setAntiAlias) {
            dc.setAntiAlias(true);
        }
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();

        var min = System.getClockTime().min;
        if (min != _lastMin) {
            refreshData();
            _lastMin = min;
        }
        var ds = System.getDeviceSettings();

        drawRecovery(dc);
        drawStatusRow(dc, ds);
        drawDate(dc);
        if(!_sleeping) {
            drawWeather(dc);
        }
        drawTime(dc);
        drawGauges(dc);
        drawSteps(dc);
        drawBattery(dc);
    }

    // ------------------------------------------------------------------
    // data (once a minute)
    // ------------------------------------------------------------------

    // Newest valid Body Battery sample (0..100), or null.
    // :period as a Number = number of samples (one every ~3 min).  period => 1 often returns an EMPTY iterator on real
    // devices (that made the gauge flash "--"), so ask for a few samples and take the first one that has data.
    private function readBodyBattery() as Number or Null {
        if (!((Toybox has :SensorHistory) && (SensorHistory has :getBodyBatteryHistory))) {
            return null;
        }
        var it = SensorHistory.getBodyBatteryHistory({ :period => 3 });
        if (it == null) {
            return null;
        }
        var smp = it.next();
        while (smp != null) {
            if (smp.data != null) {
                return smp.data.toNumber();
            }
            smp = it.next();
        }
        return null;
    }

    private function refreshData() as Void {
        _temp = null;
        _rain = null;
        _uv = null;
        _cat = 1;
        if (Toybox has :Weather) {
            var c = Weather.getCurrentConditions();
            _night = isNight(c);
            if (c != null) {
                if (c.condition != null) {
                    _cat = weatherCategory(c.condition);
                }
                if (c.temperature != null) {
                    var t = c.temperature;
                    if (System.getDeviceSettings().temperatureUnits == System.UNIT_STATUTE) {
                        t = t * 9.0 / 5.0 + 32.0;
                    }
                    _temp = Math.round(t).toNumber();
                }
                if (c.precipitationChance != null) {
                    _rain = c.precipitationChance;
                }
                if ((c has :uvIndex) && c.uvIndex != null) {
                    _uv = Math.round(c.uvIndex).toNumber();
                }
            }
        }
        loadWeatherIcon();

        _bb = readBodyBattery();

        var am = ActivityMonitor.getInfo();
        _rec = null;
        if ((am has :timeToRecovery) && am.timeToRecovery != null) {
            _rec = am.timeToRecovery;
        }
        var h = ActivityMonitor.getHistory();
        for (var i = 0; i < 6; i++) {
            var idx = 5 - i;
            var v = 0;
            if (h != null && idx < h.size() && h[idx].steps != null) {
                v = h[idx].steps;
            }
            _hist[i] = v;
        }
    }

    // ---- weather: condition -> category -> bitmap ----

    private function inList(v as Number, list as Array<Number>) as Boolean {
        for (var i = 0; i < list.size(); i++) {
            if (list[i] == v) { return true; }
        }
        return false;
    }

    // 0 clear, 1 partly cloudy, 2 cloudy, 3 rain, 4 snow/ice, 5 storm, 6 fog/haze, 7 wind
    private function weatherCategory(cond) as Number {
        if (inList(cond, [Weather.CONDITION_CLEAR, Weather.CONDITION_MOSTLY_CLEAR, Weather.CONDITION_FAIR])) { return 0; }
        if (inList(cond, [Weather.CONDITION_PARTLY_CLOUDY, Weather.CONDITION_PARTLY_CLEAR, Weather.CONDITION_THIN_CLOUDS])) { return 1; }
        if (inList(cond, [Weather.CONDITION_CLOUDY, Weather.CONDITION_MOSTLY_CLOUDY])) { return 2; }
        if (inList(cond, [Weather.CONDITION_RAIN, Weather.CONDITION_LIGHT_RAIN, Weather.CONDITION_HEAVY_RAIN,
                          Weather.CONDITION_SHOWERS, Weather.CONDITION_SCATTERED_SHOWERS, Weather.CONDITION_LIGHT_SHOWERS,
                          Weather.CONDITION_HEAVY_SHOWERS, Weather.CONDITION_DRIZZLE])) { return 3; }
        if (inList(cond, [Weather.CONDITION_SNOW, Weather.CONDITION_LIGHT_SNOW, Weather.CONDITION_HEAVY_SNOW,
                          Weather.CONDITION_FLURRIES, Weather.CONDITION_WINTRY_MIX, Weather.CONDITION_RAIN_SNOW,
                          Weather.CONDITION_SLEET, Weather.CONDITION_HAIL])) { return 4; }
        if (inList(cond, [Weather.CONDITION_THUNDERSTORMS, Weather.CONDITION_SCATTERED_THUNDERSTORMS])) { return 5; }
        if (inList(cond, [Weather.CONDITION_FOG, Weather.CONDITION_MIST, Weather.CONDITION_HAZE, Weather.CONDITION_HAZY])) { return 6; }
        if (cond == Weather.CONDITION_WINDY) { return 7; }
        return 1;
    }

    // Night = before sunrise or after sunset at the weather location;
    // falls back to a clock rule when sunrise/sunset are unavailable.
    private function isNight(c) as Boolean {
        if (c != null && c.observationLocationPosition != null) {
            var now = Time.now();
            var sr = Weather.getSunrise(c.observationLocationPosition, now);
            var ss = Weather.getSunset(c.observationLocationPosition, now);
            if (sr != null && ss != null) {
                return now.lessThan(sr) || now.greaterThan(ss);
            }
        }
        var h = System.getClockTime().hour;
        return (h < 6 || h >= 19);
    }

    private function loadWeatherIcon() as Void {
        var id = Rez.Drawables.WxPartlyDay;
        if (_cat == 0) {
            id = _night ? Rez.Drawables.WxClearNight : Rez.Drawables.WxClearDay;
        } else if (_cat == 1) {
            id = _night ? Rez.Drawables.WxPartlyNight : Rez.Drawables.WxPartlyDay;
        } else if (_cat == 2) {
            id = Rez.Drawables.WxCloudy;
        } else if (_cat == 3) {
            id = Rez.Drawables.WxRain;
        } else if (_cat == 4) {
            id = Rez.Drawables.WxSnow;
        } else if (_cat == 5) {
            id = Rez.Drawables.WxStorm;
        } else if (_cat == 6) {
            id = Rez.Drawables.WxFog;
        } else {
            id = Rez.Drawables.WxWind;
        }
        _wxIcon = WatchUi.loadResource(id);
    }

    // ------------------------------------------------------------------
    // sections
    // ------------------------------------------------------------------

    // Recovery: top half circle, full = 30 hours
    private function drawRecovery(dc as Dc) as Void {
        var r = p(215);
        var w = p(10);
        var start = 160;
        var end = 20;   
        var diff = start-end;
        arcCap(dc, _cx, _cy, r, start, end, w, C_TRACK);
        var rec = (_rec != null) ? _rec : 0;
        if (rec > 30) { rec = 30; }
        var sweep = diff * rec / 30;
        if (sweep > 0) {
            arcCap(dc, _cx, _cy, r, start, start - sweep, _sleeping ? w / 2 : w, C_REC);
        }
    }

    // Bluetooth / alarm / do-not-disturb (bitmaps pre-dimmed to 10% when off) + bell count
    private function drawStatusRow(dc as Dc, ds) as Void {
        var btOn = ds.phoneConnected;
        var alarmOn = ds.alarmCount > 0;
        var dndOn = (ds has :doNotDisturb) && ds.doNotDisturb;

        var n = ds.notificationCount;
        var nTxt = (n > 9) ? "9+" : n.format("%d");
        var wI = _icBtOn.getWidth();
        var hI = _icBtOn.getHeight();
        var wB = _icBell.getWidth();
        var wN = tw(dc, "9+", _fNotiCnt);
        var g8 = p(8);
        var g14 = p(14);
        var g4 = p(4);
        var total = 3 * wI + 2 * g8 + g14 + wB + g4 + wN;
        var x = _cx - total / 2;
        var cy = p(60);
        var top = cy - hI / 2;

        dc.drawBitmap(x, top, btOn ? _icBtOn : _icBtOff);
        x += wI + g8;
        dc.drawBitmap(x, cy - _icBell.getHeight() / 2, _icBell);
        x += wB + g4;
        txt(dc, x, cy, 28, nTxt, _fNotiCnt, Graphics.COLOR_WHITE, Graphics.TEXT_JUSTIFY_LEFT);
        x += wN + g14;
        dc.drawBitmap(x, top, alarmOn ? _icAlarmOn : _icAlarmOff);
        x += wI + g8;
        dc.drawBitmap(x, top, dndOn ? _icDndOn : _icDndOff);
        x += wI + g14;        
    }

    // "THU 10/12"
    private function drawDate(dc as Dc) as Void {
        var now = Time.now();
        var med = Gregorian.info(now, Time.FORMAT_MEDIUM);
        var sh = Gregorian.info(now, Time.FORMAT_SHORT);
        var dow = med.day_of_week.toString().toUpper();
        var dm = sh.day.format("%02d") + "/" + sh.month.format("%02d");
        var gap = p(30);
        var w1 = tw(dc, dow, _fDateB);
        var w2 = tw(dc, dm, _fDateR);
        var x = _cx - (w1 + gap + w2) / 2;
        dc.setColor(C_DATE, Graphics.COLOR_TRANSPARENT); // Graphics.COLOR_ORANGE
        dc.setPenWidth(p(2));
        dc.drawRoundedRectangle(x-p(8),p(89),w1+p(16),p(38),p(3));
        txt(dc, x, p(108), 24, dow, _fDateB, Graphics.COLOR_WHITE, Graphics.TEXT_JUSTIFY_LEFT);
        txt(dc, x + w1 + gap, p(107), 28, dm, _fDateR, C_DATE, Graphics.TEXT_JUSTIFY_LEFT);
    }

    // [weather] 24°  |  [drop] 20%  |  [sun] UV 5
    private function drawWeather(dc as Dc) as Void {
        var tT = (_temp != null) ? _temp.format("%d") + "°" : "--°";
        var tR = (_rain != null) ? _rain.format("%d") + "%" : "--%";
        var tU = "UV " + ((_uv != null) ? _uv.format("%d") : "--");

        var g6 = p(6);
        var g10 = p(10);
        var wI = _wxIcon.getWidth();
        var wD = _icDrop.getWidth();
        var wS = _icUv.getWidth();
        var wT = tw(dc, tT, _fWx);
        var wR = tw(dc, tR, _fWx);
        var wU = tw(dc, tU, _fWx);
        var total = wI + g6 + wT + 2 * g10 + wD + g6 + wR + 2 * g10 + wS + g6 + wU;
        var x = _cx - total / 2;
        var cy = p(152);

        dc.drawBitmap(x, cy - _wxIcon.getHeight() / 2, _wxIcon);
        x += wI + g6;
        txt(dc, x, cy, 22, tT, _fWx, Graphics.COLOR_WHITE, Graphics.TEXT_JUSTIFY_LEFT);
        x += wT + g10;
        sep(dc, x, cy - p(13), p(26));
        x += g10;
        dc.drawBitmap(x, cy - _icDrop.getHeight() / 2, _icDrop);
        x += wD + g6;
        txt(dc, x, cy, 22, tR, _fWx, Graphics.COLOR_WHITE, Graphics.TEXT_JUSTIFY_LEFT);
        x += wR + g10;
        sep(dc, x, cy - p(13), p(26));
        x += g10;
        dc.drawBitmap(x, cy - _icUv.getHeight() / 2, _icUv);
        x += wS + g6;
        txt(dc, x, cy, 22, tU, _fWx, Graphics.COLOR_WHITE, Graphics.TEXT_JUSTIFY_LEFT);
    }

    // big time + small cyan seconds (custom bitmap fonts), bottoms aligned.
    // Position is pinned: the layout is always computed for the widest time ("00:00", digits are tabular),
    // and the time is right-aligned inside that slot, so the colon, minutes and seconds never move.
    // The hours and the ":mm" part are drawn separately; the two fonts have identical metrics, so the
    // result is pixel-identical to a single string.  Always-on display (_sleeping): same layout, but the
    // hours use the outlined font (minutes stay normal) and there are no seconds.
    private function drawTime(dc as Dc) as Void {
        var t = timeString();
        var colon = t.find(":")+1;
        var hours = t.substring(0, colon);               // "hh:"
        var rest = t.substring(colon, t.length());       // "mm"
        var wSlot = tw(dc, "00:00", _fTime);
        var wS = tw(dc, "00", _fSec);
        var gap = p(8);
        var left = _cx - (wSlot + gap + wS) / 2;
        var timeRight = left + wSlot;
        var cy = p(224);                       // centre of the big digits
        var just = Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER;
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(timeRight, cy, _sleeping ? _fTimeHatch : _fTime, rest, just);
        dc.drawText(timeRight - tw(dc, rest, _fTime), cy, _sleeping ? _fTimeOutline : _fTime, hours, just);
        if (!_sleeping) {
            var sec = System.getClockTime().sec.format("%02d");
            var bottom = cy + p(38);           // = cy + 76/2
            dc.setColor(C_SECS, Graphics.COLOR_TRANSPARENT);
            dc.drawText(timeRight + gap, bottom - p(13), _fSec, sec,
                        Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        }
    }

    // heart-rate gauge (left) and body-battery gauge (right)
    private function drawGauges(dc as Dc) as Void {
        var hr = null;
        var info = Activity.getActivityInfo();
        if (info != null && info.currentHeartRate != null) {
            hr = info.currentHeartRate;
        }
        var cy = p(340);
        if (!_sleeping) {
            // heart rate, gauge scale 0..190 bpm
            gaugeBlock(dc, _cx - p(124), cy, (hr != null) ? hr / 190.0 : 0.0, C_HR,
                    (hr != null) ? hr.format("%d") : "--", _icHeart);
        }
        // body battery, 0..100
        gaugeBlock(dc, _cx + p(124), cy, (_bb != null) ? _bb / 100.0 : 0.0, C_BB,
                   (_bb != null) ? _bb.format("%d") : "--", _icBolt);
    }

    private function gaugeBlock(dc as Dc, cx, cy, frac, color, valueTxt, icon) as Void {
        var r = p(44);
        gauge(dc, cx, cy, frac, color);
        txt(dc, cx, cy, 24, valueTxt, _fGauge, Graphics.COLOR_WHITE, Graphics.TEXT_JUSTIFY_CENTER);
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.fillCircle(cx, cy + r, p(19));                       // clears the ring ends behind the icon
        dc.drawBitmap(cx - icon.getWidth() / 2, cy + r - icon.getHeight() / 2, icon);
    }

    // [feet] 8,432 and the last-7-days bars (today = brightest)
    private function drawSteps(dc as Dc) as Void {
        var am = ActivityMonitor.getInfo();
        var steps = (am.steps != null) ? am.steps : 0;
        var sTxt = withCommas(steps);
        var w = tw(dc, sTxt, _fSteps);
        var gap = p(6);
        var wF = _icFeet.getWidth();
        var cy = p(308);
        var x = _cx - (wF + gap + w) / 2;
        dc.drawBitmap(x, cy - _icFeet.getHeight() / 2, _icFeet);
        txt(dc, x + wF + gap, cy, 24, sTxt, _fSteps, Graphics.COLOR_WHITE, Graphics.TEXT_JUSTIFY_LEFT);

        var vals = [_hist[0], _hist[1], _hist[2], _hist[3], _hist[4], _hist[5], steps];
        var maxV = 1;
        for (var i = 0; i < 7; i++) {
            if (vals[i] > maxV) { maxV = vals[i]; }
        }
        var bw = p(11);
        var bg = p(5);
        var x0 = _cx - (7 * bw + 6 * bg) / 2;
        var base = p(400);
        for (var i = 0; i < 7; i++) {
            var h = p(58) * vals[i] / maxV;
            if (h < p(5)) { h = p(5); }
            dc.setColor((i == 6) ? C_STEPS : dim(C_STEPS, 85), Graphics.COLOR_BLACK);            
            dc.setPenWidth(p(2));
            if(_sleeping) {
                dc.drawRoundedRectangle(x0 + i * (bw + bg), base - h, bw, h, p(3));
            } else {
                dc.fillRoundedRectangle(x0 + i * (bw + bg), base - h, bw, h, p(3));
            }
        }
    }

    // battery frame bitmap + live fill + "9d"
    private function drawBattery(dc as Dc) as Void {
        var stats = System.getSystemStats();
        var lvl = stats.battery;
        var txtS = lvl.toNumber().format("%d") + "%";
        if ((stats has :batteryInDays) && stats.batteryInDays != null) {
            txtS = stats.batteryInDays.toNumber().format("%d") + "d";
        }
        var low = (lvl < 20.0);
        var frame = low ? _icBattLow : _icBatt;
        var w = tw(dc, txtS, _fBatt);
        var wF = frame.getWidth();
        var hF = frame.getHeight();
        var gap = p(10);
        var x = _cx - (wF + gap + w) / 2;
        var cy = p(431);
        var top = cy - hF / 2;

        dc.drawBitmap(x, top, frame);
        var fw = (p(46) * lvl / 100.0).toNumber();     // inner fill area is 46 x 20 px
        if (fw > 0) {
            dc.setColor(low ? 0xFF4D4D : C_BATT, Graphics.COLOR_BLACK);
            dc.fillRoundedRectangle(x + p(3), top + p(3), fw, p(20), p(3));
        }
        txt(dc, x + wF + gap, cy, 22, txtS, _fBatt, Graphics.COLOR_WHITE, Graphics.TEXT_JUSTIFY_LEFT);
    }

    // ------------------------------------------------------------------
    // helpers
    // ------------------------------------------------------------------

    // cap = digit height in design px; the vector :size is cap / CAP_K
    private function mkFont(cap, bold) {
        var px = (cap * _s / CAP_K + 0.5).toNumber();
        if (Graphics has :getVectorFont) {
            var faces = bold ? ["BionicBold", "RobotoCondensedBold", "RobotoBold"]
                             : ["BionicRegular", "RobotoRegular", "RobotoCondensedRegular"];
            var f = Graphics.getVectorFont({ :face => faces, :size => px });
            if (f != null) { return f; }
        }
        if (cap >= 60) { return Graphics.FONT_NUMBER_HOT; }
        if (cap >= 36) { return Graphics.FONT_NUMBER_MEDIUM; }
        if (cap >= 22) { return Graphics.FONT_MEDIUM; }
        if (cap >= 16) { return Graphics.FONT_SMALL; }
        return Graphics.FONT_TINY;
    }

    private function p(v) as Number {
        return (v * _s + 0.5).toNumber();
    }

    private function dim(color as Number, pct as Number) as Number {
        var r = ((color >> 16) & 0xFF) * pct / 100;
        var g = ((color >> 8) & 0xFF) * pct / 100;
        var b = (color & 0xFF) * pct / 100;
        return (r << 16) | (g << 8) | b;
    }

    // cy = visual centre of the digits; VCENTER centres the whole line box, so nudge by a few % of cap height
    private function txt(dc as Dc, x, cy, cap, s, font, color, just) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);   // transparent: a solid background would blank out neighbours
        dc.drawText(x, cy + (cap * _s * 0.06).toNumber(), font, s, just | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    private function tw(dc as Dc, s, font) as Number {
        return dc.getTextWidthInPixels(s, font);
    }

    private function timeString() as String {
        var t = System.getClockTime();
        var h = t.hour;
        if (!System.getDeviceSettings().is24Hour) {
            h = h % 12;
            if (h == 0) { h = 12; }
            return h.format("%d") + ":" + t.min.format("%02d");
        }
        return h.format("%02d") + ":" + t.min.format("%02d");
    }

    private function withCommas(n as Number) as String {
        if (n < 1000) { return n.format("%d"); }
        return (n / 1000).format("%d") + "," + (n % 1000).format("%03d");
    }

    private function capAt(dc as Dc, cx, cy, r, deg, rad) as Void {
        var a = deg * Math.PI / 180.0;
        dc.fillCircle((cx + r * Math.cos(a)).toNumber(), (cy - r * Math.sin(a)).toNumber(), rad);
    }

    // thick arc with rounded ends (angles: 0 = 3 o'clock, counter-clockwise positive)
    private function arcCap(dc as Dc, cx, cy, r, a0, a1, w, color) as Void {
        dc.setColor(color, Graphics.COLOR_BLACK);
        dc.setPenWidth(w);
        dc.drawArc(cx, cy, r, Graphics.ARC_CLOCKWISE, a0, a1);
        capAt(dc, cx, cy, r, a0, w / 2);
        capAt(dc, cx, cy, r, a1, w / 2);
    }

    // ~89% ring, open at the bottom (where the icon sits); fills clockwise from the bottom-left end
    private function gauge(dc as Dc, cx, cy, frac, color) as Void {
        var r = p(44);
        var w = p(9);
        arcCap(dc, cx, cy, r, 250, 290, w, C_TRACK);
        var f = frac;
        if (f > 1.0) { f = 1.0; }
        if (f < 0.0) { f = 0.0; }
        var sweep = (320 * f).toNumber();
        if (sweep > 0) {
            var e = 250 - sweep;
            if (e < 0) { e += 360; }
            arcCap(dc, cx, cy, r, 250, e, w, color);
        }
    }

    private function sep(dc as Dc, x, top, h) as Void {
        dc.setColor(0x555555, Graphics.COLOR_BLACK);
        dc.setPenWidth(1);
        dc.drawLine(x, top, x, top + h);
    }
}

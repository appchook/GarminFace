## Watch-face complication

The app publishes one public complication. Its longLabel is *Gil Weather data*, and it uses complication resource ID 0. The value is an ASCII string:


1|<updated>|<interval_end>|<wmo>|<temp_c>|<precip_pct>|<rain_mm>|<uv>


| Field | Meaning |
| --- | --- |
| 1 | Format version. Ignore values with any other version. |
| updated | Unix time (UTC seconds) of the weather fetch. Use it to detect stale data. |
| interval_end | Unix time ending the hour interval used for chance, rain and UV, which started one hour earlier. |
| wmo | Current [WMO weather code](https://open-meteo.com/en/docs) from Open-Meteo, for example 0 for clear, 3 for overcast, 61–65 for rain and 95 for thunderstorm. |
| temp_c | Current temperature in °C, rounded to one decimal place. |
| precip_pct | Precipitation chance for the interval, including rain or snow (0–100). |
| rain_mm | Forecast rain for the interval in mm, rounded to two decimal places. |
| uv | UV index at the start of the interval, rounded to one decimal place. |

An unavailable field is -, never 0. Before the first successful fetch, the value is 1|-|-|-|-|-|-|-. If an update fails, the previous value and its updated time remain in place.

### Subscribing from a watch face

The watch face needs the ComplicationSubscriber permission. Look up the complication once by label, then save its ID:

monkeyc
var iterator = Complications.getComplications();
var complication = iterator.next();
while (complication != null) {
    if ("Gil Weather data".equals(complication.longLabel)) {
        mWeatherId = complication.complicationId;
        Storage.setValue("weatherComplication", mWeatherId);
        break;
    }
    complication = iterator.next();
}
Complications.registerComplicationChangeCallback(method(:onComplicationChanged));
Complications.subscribeToUpdates(mWeatherId);


In the callback, read Complications.getComplication(id).value and split on |. Catch ComplicationNotFoundException in case the app is uninstalled.
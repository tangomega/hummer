# weather.gov (NWS API) and ASOS air temperature accuracy

Notes for `02-since-breakfast/sources/WeatherGovSource.ps1`. Checked 2026-12-14.

## endpoint flow and user agent

Source: https://www.weather.gov/documentation/services-web-api

- The documentation says a user agent is required: "A User Agent is required to identify your application."
  The header may be any string. The source sends `hummer-since-breakfast/0.1 (personal project)`: no email, no name.
- `/points/{lat},{lon}` returns an `observationStations` property: a link to the nearby stations, sorted
  nearest first (by distance from the forecast gridpoint). The source takes the first.
- Appending `/latest` to a station's observations endpoint gives only the newest observation:
  `/stations/{id}/observations/latest`.
- Rate limits exist, the number is not published; a refused request "may be retried after the limit clears
  (typically within 5 seconds)". The source makes three requests per read and does not retry.

Source: https://api.weather.gov/openapi.json (the API's own schema)

- `QuantitativeValue.value` is `["number","null"]` ("A measured value"): a null temperature is a normal answer.
- `unitCode` is "{unit}" or "{namespace}:{unit}". Observation temperatures use `wmoUnit:degC`. The schema lists no
  other unit for this field, so the source handles only `wmoUnit:degC` and gives `--` with a reason for any other.
- `qualityControl` is an enum Z, C, S, V, X, Q, G, B, T: "the quality control flag from the MADIS system".
  The schema does not define the letters, so the source shows the flag in the note and does not act on it.

## ASOS air temperature accuracy (the bound)

Source: Automated Surface Observing System (ASOS) User's Guide, NOAA / DoD / FAA / US Navy, March 1998,
section 3.1.1, Table 1 "Temperature Sensor--Range, Accuracy Resolution".
Copy used: https://apps.dtic.mil/sti/tr/pdf/ADA354716.pdf (and the NWS copy linked from https://www.weather.gov/media/asos/aum-toc.pdf).

| ambient temperature range | RMSE | max error | resolution |
| --- | --- | --- | --- |
| -80 F to -58 F | 1.8 F | +-3.6 F | 0.1 F |
| -58 F to +122 F | 0.9 F | +-1.8 F | 0.1 F |
| +122 F to +130 F | 1.8 F | +-3.6 F | 0.1 F |

- The guide says the hygrothermometer "meets all NWS specifications for measuring range, accuracy, and resolution".
- A difference of 1.8 F is 1.0 K, so the max error is +-1.0 C in the main range and +-2.0 C at the two ends.
  The source uses the max error (an absolute bound), not the RMSE. Outside -80 to +130 F: no bound, `--` with a reason.
- The NWS ASOS page https://www.weather.gov/asos/AmbientDewPointTemperature.html repeats that accuracy is given as
  RMSE and max error and says replacement temperature and dew point sensors (Vaisala HMP155E) are being deployed at
  ASOS sites through 2025.

## caveats

- The figures are for the 1998-era ASOS sensor. The newer probe's accuracy was not looked up here; the bound is
  the only stated figure found and is labelled with its source.
- The API does not say whether a station is ASOS, AWOS or another network. The bound is only stated for ASOS.
- The guide says 5-minute averages are rounded to the nearest whole degree F before conversion to 0.1 C. That
  rounding (up to 0.5 F, 0.28 C) is not added to the bound; the API may or may not carry the rounded value.

## which network a station belongs to (checked 2026-12-14)

- source: https://api.weather.gov/stations/KBOS and the ObservationStation schema in https://api.weather.gov/openapi.json.
- the station record has a `provider` field ("The data provider for this station. E.g., "ASOS," "MesoWest," etc.") and a `subProvider` field. KBOS gave `"provider": "ASOS-HFM"`.
- the observation itself (`/stations/{id}/observations/latest`) names no network.
- so the app lends the ASOS accuracy (+-1.0 C, -58 to 122 F) only to a station whose provider starts with `ASOS`; any other provider, or none, gives `--` with the reason. the station id alone is not taken as proof of ASOS.
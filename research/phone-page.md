# the phone page: timing a phone against the laptop over http

short reference for `01-fraction-clock/PhonePage.ps1` (`fraction-clock -Serve`).

## the round-trip bound (Cristian 1989; the same idea as the ntp offset in `RFC 5905`)

the phone reads its clock (`t0`), asks the laptop, the laptop stamps its own clock (`L`) when the
request line arrives, and the phone reads its clock again (`t3`). whatever the network did, `L`
happened between `t0` and `t3` on the phone's clock, so

- phone ahead of laptop = `(t0 + t3) / 2 - L`
- the error is at most `(t3 - t0) / 2`, half the round trip

source: F. Cristian, "Probabilistic clock synchronization", Distributed Computing 3 (1989) 146-158;
IETF `RFC 5905` section 8 (offset = ((T2 - T1) + (T3 - T4)) / 2 with the server's two stamps equal here).

the page makes 9 trips about 0.15 s apart and keeps the shortest: its bound is the tightest.

## the extra 1 ms

`Date.now()` in a browser returns whole milliseconds (ECMAScript time value: an integer number
of milliseconds since 1970-01-01T00:00:00Z), so the phone's own reading adds up to 1 ms.
source: ECMA-262, section 21.4.1.1 "Time Values and Time Range".

## phone vs UTC

phone vs UTC = (phone vs laptop) + (laptop vs UTC); the laptop's part is its own SNTP reading
(see `ntp-sntp.md`). bounds add, the worst case. with no SNTP answer the page shows phone vs
laptop only and phone vs UTC as `--`.

## port

`8642` is an arbitrary high port chosen for this app (no registry claim is made). if another
program already uses it, the server stops with an error and `-Port` picks another.

## why TcpListener, not HttpListener

`System.Net.HttpListener` on Windows needs an admin URL reservation (`netsh http add urlacl`) to
listen on anything but localhost. a raw `TcpListener` does not; Windows Defender Firewall asks
once whether to allow the app (allow it on private networks only).
source: Microsoft Learn, "HttpListener class" remarks and "Configuring namespace reservations".

# ntp and sntp v4 (`RFC 5905` and `RFC 4330`)

short reference for the wire protocol, timestamp math, uncertainty bounds, and chain climb used by `01-fraction-clock/SntpClient.ps1`.

## 48-byte packet layout (UDP port 123)

an unauthenticated NTPv4 / SNTPv4 message is 48 octets in network byte order (big-endian):

| offset (bytes) | size | field | notes |
|---|---|---|---|
| `0` | 1 | `LI` (2 bits), `VN` (3 bits), `Mode` (3 bits) | client request sends `LI=0, VN=4, Mode=3` (`0x23`); server replies `Mode=4` |
| `1` | 1 | `Stratum` | `0` unspecified/KoD, `1` primary reference, `2..15` secondary, `16` unsynchronized |
| `2` | 1 | `Poll` | signed `int8`, log2 seconds |
| `3` | 1 | `Precision` | signed `int8`, log2 seconds (clock tick resolution is `2^precision` s) |
| `4..7` | 4 | `Root Delay` | NTP short format: signed 16.16 fixed-point seconds |
| `8..11` | 4 | `Root Dispersion` | NTP short format: unsigned 16.16 fixed-point seconds |
| `12..15` | 4 | `Reference ID` | meaning depends on `Stratum` (see below) |
| `16..23` | 8 | `Reference Timestamp` | time server clock was last set or corrected |
| `24..31` | 8 | `Origin Timestamp` (`T1` echo) | server copies client's transmit timestamp here; client checks match |
| `32..39` | 8 | `Receive Timestamp` (`T2`) | time request arrived at server |
| `40..47` | 8 | `Transmit Timestamp` (`T3`) | time reply departed server |

- **sources:** IETF RFC 5905 (*Network Time Protocol Version 4: Protocol and Algorithms Specification*, sections 7.3 and 7.4), https://www.rfc-editor.org/rfc/rfc5905 ; IETF RFC 4330 (*Simple Network Time Protocol (SNTP) Version 4*, section 4), https://www.rfc-editor.org/rfc/rfc4330

## 64-bit ntp timestamps and epoch

- an NTP timestamp is a 64-bit unsigned fixed-point number in seconds since `1900-01-01T00:00:00Z`: 32 bits of integer seconds followed by 32 bits of fractional seconds (`fraction / 2^32` s, resolution about `232.8 ps`).
- the fixed offset between the NTP epoch (`1900-01-01`) and the Unix epoch (`1970-01-01`) is `2208988800` seconds (70 years including 17 leap years).
- 32-bit NTP era 0 wraps on `2036-02-07T06:28:16Z`.
- **source:** IETF RFC 5905, section 6 (*Data Types*).

## round-trip delay, clock offset, and uncertainty

given client transmit time $T_1$, server receive time $T_2$, server transmit time $T_3$, and client receive time $T_4$:

- **round-trip delay:** $\delta = (T_4 - T_1) - (T_3 - T_2)$
- **clock offset** (server minus client): $\theta = \frac{(T_2 - T_1) + (T_3 - T_4)}{2}$
- **path asymmetry bound (`± to server`):** because outbound and return network paths can be asymmetric up to the entire round-trip time, a single exchange bounds offset error relative to that server to $\pm \frac{\delta}{2}$.
- **synchronization distance (`± to UTC`):** RFC 5905 defines peer synchronization distance as $\lambda = \frac{\delta}{2} + \epsilon$, and total root synchronization distance to the primary UTC reference combines half the round-trip and server root delays with server root dispersion:
  $\lambda_{\text{UTC}} = \frac{\delta}{2} + \frac{\text{root\_delay}}{2} + \text{root\_dispersion}$.
- **16.16 short resolution:** `Root Delay` and `Root Dispersion` use NTP 32-bit short format (16 bits integer, 16 bits fraction), giving a wire quantization step of $2^{-16}\text{ s} \approx 0.01526\text{ ms}$.
- **sources:** IETF RFC 5905, sections 6, 8 (*On-Wire Protocol*), and 10 (*Clock Filter Algorithm*).

## client rate limiting and kiss-o'-death backoff

- RFC 4330 section 10 recommends SNTP clients never poll a server more frequently than strictly needed and enforce a minimum spacing between packets, while RFC 5905 section 7.4 / RFC 4330 section 8 require clients receiving a Kiss-o'-Death packet (`RATE`, `DENY`, `RSTR`) to back off immediately and avoid retrying the server.
- `01-fraction-clock/SntpClient.ps1` enforces at most 1 query per server per run, a 4-second minimum interval per endpoint, and a hard 6-query ceiling across initial probes and chain climbs.
- **sources:** IETF RFC 4330, sections 8 (*Kiss-o'-Death Packet*) and 10 (*Best Practices*); IETF RFC 5905, section 7.4 (*The Kiss-o'-Death Packet*).

## reference identifier (`RefID`) and climbing the chain

the 4-byte `Reference ID` field changes meaning by stratum:

- **stratum 0 (Kiss-o'-Death / unspecified):** `LI = 3` and `Stratum = 0`. `RefID` holds a 4-byte ASCII kiss code such as `RATE` (rate limited), `DENY` (access denied), or `RSTR` (restricted). the client must not treat the timestamps as valid time and must back off.
- **stratum 1 (primary server):** `RefID` holds a left-justified, zero-padded 4-byte ASCII code naming the directly attached reference clock (for example `GPS`, `PPS`, `ATOM`, `NIST`, `WWVB`, `DCF`, `MSF`, `GOES`). this is a self-reported string from the server (`S`), not independently verified over UDP.
- **stratum 2 to 15 (secondary server):** for IPv4 upstream peers, `RefID` holds the 4-byte IPv4 address of the upstream server; for IPv6 upstream peers, RFC 5905 specifies the first 4 octets of the MD5 hash of the IPv6 address (which is not routable as an IPv4 host and may not answer UDP/123).
- **chain climb rule:** when `Stratum >= 2` and `RefID` decodes to a non-reserved IPv4 address, probing that IPv4 host on UDP/123 can reveal the next link up the synchronization tree toward stratum 1. any hop that times out, refuses, or carries a hashed/unroutable IPv6 `RefID` ends the climb honestly at `-- chain stops here` with the reason.
- **sources:** IETF RFC 5905, sections 7.3 and 7.4; IETF RFC 4330, sections 4 and 8 (*Kiss-o'-Death Packet*); IANA NTP Reference Identifier assignments (RFC 5905 section 7.3).

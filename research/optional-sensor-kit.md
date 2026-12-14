# optional sensor kit: SHT45 and pvvx BLE thermometer

checked 2026-12-14. claims below are used by `02-since-breakfast/sources/Sht45Source.ps1` and
`PvvxBleSource.ps1`.

## Sensirion SHT4x datasheet

- document: Sensirion, "SHT4x Datasheet", D1, Version 7.3 - June 2026, 25 pages.
- url: https://sensirion.com/media/documents/33FD6951/6555C40E/Sensirion_Datasheet_SHT4x.pdf
  (landing page: https://sensirion.com/resource/datasheet/sht4x)
- text extracted with `pdftotext -layout`; figure 13 read by eye from the rendered page 7.

### address, command, response (section 4.5 Table 8, Figure 1)
- Figure 1 pseudo code: `i2c_write(i2c_addr=0x44, tx_bytes=[0xFD])`, `wait_seconds(0.01)`,
  `i2c_read(... number_of_bytes=6)`.
- Table 8: "0xFD measure T & RH with high precision (high repeatability)", 6 bytes,
  "[2 * 8-bit T-data; 8-bit CRC; 2 * 8-bit RH-data; 8-bit CRC]".
- Table 5: tMEAS,h (high repeatability) 6.9 ms typ, 8.3 ms max. the live read waits 20 ms.

### checksum (section 4.4, Table 7)
- "Polynomial 0x31 (x8 + x5 + x4 +1)", "Initialization 0xFF", "Reflect Input/Output false/false",
  "Final XOR 0x00", "Examples CRC(0xBEEF) = 0x92". the test suite checks this vector.

### conversion (section 4.6, equation 2)
- T = (-45 + 175 * S_T / (2^16 - 1)) degC. so 0 ticks is -45 C and 65535 ticks is 130 C.
- N.B. 2 of the same section: dividing by 2^16 instead adds less than 0.003 C (not used here).

### accuracy used for the bound (section 2.2 Table 2 and Figure 13)
- Table 2, "SHT45 T Accuracy": typ. 0.1 C; max. "see Figure 13".
- Figure 13, "SHT45 typical and maximal temperature accuracy" (graph, y axis +/-0.0 to 1.0 C,
  x axis -40 to 120 C). read by eye: the max (dashed) line sits on the +/-0.3 C gridline from
  -40 C until about +90 C, then rises to about +/-0.6 C at +125 C. the typ (solid) line reads
  0.2 C at -40 to -20 C, 0.1 C from about 0 to 60 C, 0.2 C near 90 C, 0.4 C near 125 C.
- decision: the code uses the max line, 0.3 C, only from -40 C to +80 C, which is clear of the
  knee near 90 C. outside that range the bound is `--` with a reason. the typical 0.1 C is not
  used as a bound. the graph reading is approximate; the 0.3 value is the part that is clear.
- section 2.3: best performance in 5 C ... 60 C; long exposure outside may offset the RH signal
  (humidity only; not used).

## pvvx ATC_MiThermometer

- repository: https://github.com/pvvx/ATC_MiThermometer (README.md, master branch).
- section "Custom format advertisement (service data UUID 0x181A)": "Custom extended format in
  0.01 units (all data little-endian)". struct, total size 19: size = 18, uid = 0x16, UUID =
  0x181A, MAC[6] ("[0] - lo, .. [6] - hi digits"), temperature int16 x 0.01 degree, humidity
  uint16 x 0.01 %, battery_mv uint16, battery_level uint8 0..100, counter uint8, flags uint8.
- so the temperature of -5.25 C is the int16 -525, bytes F3 FD. the source accepts the payload
  alone (15 bytes), type+uuid+payload (18) or size+type+uuid+payload (19).
- hardware revisions (README, LYWSD03MMC table): B1.4 uses SHTC3; B1.5 SHTC3; B1.6, B1.7, B1.9,
  B2.0 use SHT4x at 0x44. the B1.4 chipset text says "SHTV3 sensor", which disagrees with the
  table's SHTC3. newer 2025 "PCB Mark" boards use "clones" of SHT4x or SHTC3 sensors.
- consequence: the advertisement carries no revision or sensor chip, and clones exist, so no
  datasheet bound can be chosen from the data. the reading's bound is `--` with the reason
  "sensor revision unknown; measure side by side".
- not found: a specific issue-tracker thread on revisions. the README table is the source used.
- the README fetch was summarised by a web tool, not read as raw text: re-read the README
  before relying on the exact revision list.
- fixture MACs (`A4:C1:38:00:00:0x`) are invented; no real device is recorded.

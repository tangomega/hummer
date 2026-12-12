# Deep-page spec (one JSON file per rung: rungs/deep/<rung>.json)

Rendered into a 100-column terminal mock (IBM Plex Mono, tangoSHELL colours). Keep every text field short; plain lowercase-ish words; no hype.

{
  "rung": "month",                       // file name stem
  "title": "month · kept by the Moon",    // header, <= 50 chars
  "headline": "moon 2.83 days old",       // big first line, <= 40 chars (shown in bone)
  "headline_accent": "9.5 % through",     // same line, ember, <= 30 chars
  "subline": "new moon tue 8 dec 6:51 PM · next thu 7 jan 2:24 PM",   // <= 90 chars
  "ruler": {
    "left": "tue 8 dec",                  // label under left end, <= 14 chars
    "right": "thu 7 jan",                 // label under right end; "--" if the unit has no end yet
    "open_end": false,                    // true = right part drawn dotted (unit not ended)
    "scale": "linear",                    // "linear" or "log" (say what log runs over in subline)
    "now": 0.095,                         // 0..1 position of now on the ruler
    "markers": [                          // 3-8 ticks; label <= 14 chars; row 1 = under ruler, row 2 = second line
      {"pos": 0.0, "label": "new", "row": 1},
      {"pos": 0.5, "label": "full", "row": 1}
    ],
    "bands": [                            // optional shaded spans, max 4, label <= 14 chars
      {"from": 0.1, "to": 0.3, "label": "ice age"}
    ]
  },
  "zoom": null,                           // optional second smaller ruler, same shape as "ruler" plus "title" (<= 40 chars)
  "off_line": "your laptop is off by 1 in 7 million of this month",   // <= 90 chars; above the handover use the keepers' ± instead
  "facts": ["...", "...", "..."],         // exactly 3, each <= 90 chars, true and sourced in your report
  "why": "why the Moon keeps it: ...",    // <= 2 lines of <= 90 chars total 180
  "labels": "C"                           // dominant label: M, C or S
}
Use the 2026-12-11 2:40:07.5 PM Central instant. Only facts that are in your report; nothing new.

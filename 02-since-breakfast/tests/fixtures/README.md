# replay fixtures

`replay-slice.csv` and `replay-slice-gap.csv` are verbatim rows of the UCI appliances energy
prediction dataset (Candanedo, Feldheim, Deramaix 2017, CC BY 4.0, DOI 10.24432/C5VC8G), in the
repo's trimmed form (columns `date`, `T1`..`T9`, `T_out`, values to 4 decimals).

- `replay-slice.csv`: the header and 40 rows, 2016-01-12 07:00:00 to 13:30:00, copied unchanged from
  `data/replay/uci-appliances-energy-2016.csv`.
- `replay-slice-gap.csv`: the same rows, except one deliberately blanked cell (`T3` at
  2016-01-12 07:50:00) to test that a gap reads as `--`, never as a value.

The files carry no comment line because the loader reads the header from line 1.

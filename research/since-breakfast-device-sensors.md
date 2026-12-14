# device sensors for `02-since-breakfast/` (windows thermal zones, linux sysfs)

short reference for the claims used by `sources/WindowsThermalZoneSource.ps1` and `sources/LinuxSysfsSource.ps1`.
none of these sensors measures room air, and none states an accuracy, so readings carry `--` for the bound.

## windows: `\Thermal Zone Information(*)\Temperature`

- the performance counter set `Thermal Zone Information` has one `Temperature` counter per ACPI thermal zone, in kelvin. observed locally on Windows 11 (non-elevated shell, 2026-12-14): instances `\_tz.tzs0` and `\_tz.tzs1` with whole-kelvin values (315/314 in the first run, 318/313 in a later one). Get-Counter works without administrator rights.
- the WMI view of the same counters is the class `Win32_PerfFormattedData_Counters_ThermalZoneInformation`. a Microsoft Learn page for that class was requested at `learn.microsoft.com/en-us/windows/win32/cimwin32prov/win32-perfformatteddata-counters-thermalzoneinformation` and returned 404, so **no Microsoft primary source for the unit or accuracy was found**. the kelvin unit rests on the observed values (about 313 to 318, which only make sense in kelvin) and on a third-party enumeration of the counters: https://github.com/nikvoronin/AllPerformanceCounters (states Temperature is in kelvin). treat the unit claim as observed, not as Microsoft-stated.
- no source found states the counter's accuracy, so the bound is `$null` with reason `accuracy not documented`. the counter is whole kelvin, so the step is 1 C.
- kelvin to Celsius: `C = K - 273.15`, exact by the SI definition of the kelvin.
- `root/wmi` class `MSAcpi_ThermalZoneTemperature` was **not** used: on this machine in a non-elevated shell, `Get-CimInstance -Namespace root/wmi -ClassName MSAcpi_ThermalZoneTemperature` fails with `Access denied` (checked 2026-12-14, `IsInRole(Administrator)` was `False`). it also reports tenths of a kelvin (third-party note: https://javadoc.io/static/com.github.oshi/oshi-core/4.9.2/oshi/driver/windows/wmi/MSAcpiThermalZoneTemperature.html), a different scale from the counter.
- the counter set name is English; a Windows with a localized counter set may not match the path. not tested here.

## linux: sysfs thermal zones

- Linux kernel documentation, *Linux Thermal sysfs API*, https://www.kernel.org/doc/html/latest/driver-api/thermal/sysfs-api.html . fetched text lists `/sys/class/thermal/thermal_zone[0-*]/temp` as "Current temperature" and `type` as "Type of the thermal zone". **the fetched text did not state the unit.** the millidegree Celsius unit for `thermal_zone*/temp` is widely used (and is what the plugin assumes) but was not confirmed from this page in this session; it is unverified here and should be checked against a real machine (a value such as `41850` meaning 41.85 C) before the plugin is trusted on one.
- the same page also lists, for hwmon-style zones, `name` as "The type of the thermal zone devices" and `temp[1-*]_input` as "The current temperature of thermal zone [1-*]".

## linux: power_supply temperature

- Linux kernel ABI, `sysfs-class-power`, https://www.kernel.org/doc/Documentation/ABI/testing/sysfs-class-power . under "Battery and USB properties", `temp` has valid values "Represented in 1/10 Degrees Celsius". so `298` means 29.8 C, step 0.1 C.

## linux: hwmon

- Linux kernel documentation, *Naming and data format standards for sysfs files* (hwmon), https://www.kernel.org/doc/html/latest/hwmon/sysfs-interface.html . fetched text: `name` is "The chip name."; `temp[1-*]_input` is "Temperature input value." the page implies millidegree Celsius as the default (it says voltage-based sensors use "millivolt instead of millidegree Celsius"), but the fetched text did not give a unit line for temperature. millidegree is therefore **implied, not directly quoted** in what was read; same caveat as above.

## what this means for the plugins

- no source states an accuracy: bound `$null`, reason `accuracy not documented`, display `--` for sub-degree steps and a whole number for the Windows whole-kelvin source.
- the linux plugin has never been run on a Linux machine; its tests use hand-written fixture text only.

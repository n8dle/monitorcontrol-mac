# MonitorControl

A small menu-bar app for an external monitor on Apple silicon (built for a Dell P2415Q): DDC/CI
brightness on the F1/F2 keys, plus Day / Evening / Night brightness presets that follow the sun.
It replaces [MonitorControl](https://github.com/MonitorControl/MonitorControl) for this setup,
but it is a separate app and is not affiliated with that project.

## Features

- **Presets by time of day.** Day runs from sunrise to sunset, Evening from sunset to the night
  start (23:00 by default), and Night from the night start to sunrise. Each preset has its own
  brightness, set in Settings.
- **Smooth changes.** A scheduled change fades over 10 seconds.
- **Manual override.** A change made with F1/F2, the menu slider or a preset tile lasts until the
  next phase change, or until the Mac wakes or the monitor reconnects. Then the preset is set again,
  with no fade. A manual level equal to a preset selects that preset's tile; any other level
  selects none. Clicking a tile applies that preset at once.
- **F1/F2.** Brightness moves in 16 steps, like on the built-in display; hold ⌥⇧ for 64 finer
  steps. A brightness indicator in the style of the macOS 26 "Display" indicator shows the level
  (a Liquid Glass panel at the top right). The system one stays empty for external monitors.
- **Sun times are calculated on this Mac** from your location. On first launch the app asks for
  Location Services and looks up your location once. You can also enter coordinates by hand in
  Settings.
- **Launch at login** is set up on the first launch from `/Applications` or `~/Applications`.
  Turn it off in Settings.

## Requirements

- macOS 14 Sonoma or newer, Apple silicon. Built and tested on macOS 26 with an M1.
- An external monitor that supports DDC/CI brightness. It was tested with a Dell P2415Q on
  USB-C → DisplayPort.

## Install

1. Download `MonitorControl.zip` from [Releases](https://github.com/n8dle/monitorcontrol-mac/releases),
   unzip it and move **MonitorControl.app** to Applications.
2. The app is ad-hoc signed, not notarized, so macOS blocks the first launch. Open System
   Settings → Privacy & Security and click **Open Anyway**.
3. Allow **Accessibility** when asked (needed for F1/F2), and Location Services if you want sun
   times from your location.

## Build from source

```bash
scripts/build-app.sh            # → dist/MonitorControl.app and dist/MonitorControl.zip
scripts/build-app.sh --install  # also copies it to /Applications (~/Applications if the original MonitorControl is there)
```

The install never quits or removes the original MonitorControl. Don't run both at once: each one
catches F1/F2 and sets the brightness on its own.

On first launch, turn on **Accessibility** for MonitorControl when asked (System Settings →
Privacy & Security). The app needs it for F1/F2.

The icon is the SF Symbol `display` in monochrome, drawn with `swift scripts/make-icon.swift
Resources/AppIcon.png`. The build script turns that PNG into `AppIcon.icns`.

Log: `~/Library/Logs/MonitorControl.log`.

## License

[Apache License 2.0](LICENSE). See [NOTICE](NOTICE).

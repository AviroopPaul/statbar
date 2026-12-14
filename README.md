# Statbar

A tiny native macOS menu bar system monitor. Plain `swiftc`, no dependencies, no Xcode project.

The menu bar shows a colored dot (green under 60%, yellow 60 to 79%, red 80% and up) and a percentage. Choose what it shows from the menu: RAM (default), CPU, Disk, or RAM + CPU.

The dropdown shows memory (used, pressure, swap, cached), CPU (user/system, load), GPU, disk, network rates, battery, thermal state, uptime, and the top 3 processes by memory.

## Efficiency

- One timer (1s, 2s or 5s, with tolerance). While the menu is closed it only reads what the icon needs.
- Network, disk, GPU, battery and process scans only run while the menu is open. Top processes are computed once per open.
- Menu items are created once and updated in place.

## Build and install

```
./build.sh      # builds build/Statbar.app
./install.sh    # builds, copies to ~/Applications, relaunches
```

`build/Statbar.app/Contents/MacOS/Statbar --dump` prints every stat to stdout and exits.

Regenerate the icon with `swift scripts/make-icon.swift && iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns`.

<p align="center">
  <img src="Recursos/Signalo.png" width="128" alt="Signalo icon">
</p>

<h1 align="center">Signalo</h1>

<p align="center">A live Wi‑Fi meter for your Mac: see how strong your signal is right now, how your connection is doing, and how far your router reaches.</p>

<p align="center">
  <a href="https://signaloapp.pages.dev">Website</a> · <a href="../../releases/latest">Download</a> · <a href="https://ko-fi.com/vitorsb">Buy me a coffee ☕</a> · <a href="https://github.com/vitorsb21/signalo-android">Signalo for Android</a>
</p>

<p align="center">
  <img src="docs/live.png" width="720" alt="Signalo Live tab">
</p>

## Features

**Live tab**

- **Signal gauge:** signal strength in percent and dBm, updated every second, with a plain‑English rating (Excellent, Good, Fair, Weak, Very weak).
- **Wi‑Fi details:** link speed between your Mac and the router, interference (noise and signal margin), band (2.4, 5 or 6 GHz) and channel.
- **Connection:** how fast the router and the internet answer, how many replies get lost, and how much the timing wobbles. If the internet is slow but the router is fast, the problem is your provider, not your Wi‑Fi.
- **Speed test:** download and upload in about 15 seconds, only when you press the button. Past tests are kept in a **history** with your average and best download.
- **Signal history:** a chart of the last 5 minutes.

**Range tab**

<p align="center">
  <img src="docs/range.png" width="720" alt="Signalo Range tab">
</p>

- **How far you are from the router**, estimated from signal strength.
- **A range map** with the router in the middle and rings showing how far excellent, good, weak and edge signal reach.
- **Meters or feet.**
- **Calibration:** stand next to your router, press one button, and Signalo learns how strong your router really is, for better estimates.

**Neighbors tab**

- **How many Wi‑Fi networks are around you**, on a radar with your network in the middle. Networks on your channel show in red; click a dot to see its channel and signal.
- **A plain answer:** whether your channel is all yours, fine, busy or crowded, and if a better channel is free, which one.
- **How do I change it?** opens your router's page with the steps. After you switch, Signalo shows a before‑and‑after.
- Searches again by itself every 45 seconds. Signalo only counts your neighbors' networks; it never shows or stores their names.

Distances are estimates. Walls, doors and furniture weaken the signal, so a spot behind a wall will look farther away than it is.

## Privacy

- macOS only lets apps read your Wi‑Fi network's name with **Location** permission, so Signalo asks for it. It never reads or stores where you are.
- Distance is estimated from signal strength only. No GPS.
- Everything stays on your Mac. No account, no tracking, nothing is shared or uploaded.
- The only internet use: a tiny check to `1.1.1.1` every 2 seconds to time your connection, and the speed test (Cloudflare's speed servers), which runs only when you press it.

## Requirements

- macOS 13 Ventura or later.
- Any Mac with Wi‑Fi, Intel or Apple Silicon.

## Install

1. Download `Signalo.dmg` from the [latest release](../../releases/latest) and open it.
2. Drag **Signalo** onto the **Applications** folder in the window that appears.
3. Signalo isn't signed with a paid Apple Developer ID, so macOS blocks it the first time. Open it once, click **Done**, then go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to Signalo. The installer window shows these steps too.
4. Click **Continue** on the privacy screen and **Allow** when macOS asks for Location, so Signalo can show your network name.

## Build from source

You only need Apple's Command Line Tools (`xcode-select --install`). No Xcode project.

```bash
git clone https://github.com/vitorsb21/signalo.git
cd signalo
./build.sh
open Signalo.app
```

To make the installer (`Signalo.dmg`, with the drag‑to‑Applications window), run `./empacotar.sh` instead.

`build.sh` makes a universal app (Intel and Apple Silicon) and signs it ad‑hoc. Each new build looks like a new app to macOS, so it asks for Location permission again.

The app icon is drawn in code: `swift Ferramentas/gerar-icone.swift Recursos/Signalo.png`.

## How it works

- Signal, noise, link speed, band and channel come from Apple's CoreWLAN framework, which also scans for the networks around you in the Neighbors tab.
- Router and internet response times use the system `ping` tool; the router address comes from the system routing table.
- The speed test downloads over 4 connections at once from `speed.cloudflare.com` for 8 seconds, then uploads for 6 seconds.
- Distance uses the log‑distance path loss model: signal drops by about 30 dB every time the distance grows 10×, indoors. Calibrating replaces the default "signal at 1 meter" with your router's real value.

## Support

Signalo is free. If it helps you find the best spot for your Wi‑Fi, you can [buy me a coffee on Ko-fi](https://ko-fi.com/vitorsb) ☕

## License

Copyright © 2026 Vitor Baltazar.

Signalo is free software, released under the [GNU General Public License v3.0](LICENSE) starting with version 1.2. You can use, study, share and change it, but any copy or modified version you distribute must also be released under the GPL-3.0, with its source code. Versions 1.0 to 1.1.2 were released under the MIT License.

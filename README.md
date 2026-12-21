# Sunrice

A pomodoro timer for macOS where the sun rises and sets on your work.

![Sunrice: a sun moving along an arc, a pause button and a row of rice grains](screenshot.png)

The sun travels along the arc: the left segment is 25 minutes of focus, the right one is a 5-minute break. Every focus + break is a grain of rice. Drag left or right on the grains to choose how many cycles run back to back (1 to 24).

## Download

Get `Sunrice.zip` from the [Releases](../../releases) page, unzip it and move Sunrice to Applications.

Sunrice is free and not notarized by Apple, so the first time macOS warns that it can't verify the developer. Open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**.

## How it works

- **Play / Pause**: Space bar or the big button.
- **Restart**: click to restart the current grain. Hold for 3 seconds to start over from the first grain.
- **Title**: click the title at the top to name your session. Enter or Esc saves it.
- **Time left**: hover the sun.

Requires macOS 13 or later. The time pill uses Liquid Glass on macOS 26 and later.

## Build from source

You need a Mac with Xcode or the Command Line Tools (`xcode-select --install`).

```sh
bash build.sh
open build/Sunrice.app
```

Custom sounds go in `Resources/Sounds` (see the README there).

## Credits

Designed by [Ruben Venafro](https://www.instagram.com/by.erro/). Vibe-coded.

## Rights

© 2026 Ruben Venafro (by.erro). All rights reserved, including code, icon and sounds. You're free to download Sunrice and use it, but please don't reuse, modify or redistribute it without permission.

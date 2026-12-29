# DEADHALL

A first-person survival shooter for **Apple Watch Series 3** (watchOS 8), built the way
Mindkeeper proved was possible: a lightweight raycasting 3D engine that runs on the old S3 chip.

You roam fog-shrouded halls while the undead close in from every side, in escalating waves.

## Controls
- **Hold anywhere** on the screen to walk forward.
- **Slide your thumb left / right** (while holding) to turn.
- **Auto-fire:** line an enemy up under the center crosshair and your weapon fires on its own.
  The crosshair turns red and the enemy gets a red bracket when you're locked on.
- Clear a wave and the next, bigger one spawns. See how far you get.

---

## Building it without a Mac

You don't need a Mac to compile this. GitHub will build it for you on one of their Macs,
free, for public repositories.

### 1. Put this project on GitHub
1. Make a free account at github.com.
2. Create a **new public repository** (public = free Mac build minutes).
3. Upload every file in this folder, keeping the folder structure intact
   (the easiest way: on the repo page, "Add file" -> "Upload files", then drag the whole
   folder in. Or use `git` if you know it.)

### 2. Let it build
- The moment you push the files, the workflow in `.github/workflows/build.yml` runs.
- Go to the **Actions** tab of your repo, click the running job, and wait for it to finish
  (a few minutes). If it's green, scroll to the bottom and download the **`DeadHall-ipa`**
  artifact. Unzip it to get `DeadHall.ipa`.
- If it's red, open the failed step and copy the error to me — this is a v1 built without a
  compiler in front of me, so the first run may need a small fix. Totally normal.

### 3. Install it on your watch (from your Windows PC)
You install the iPhone app; it carries the watch app to your paired Apple Watch.

1. Install **Sideloadly** (sideloadly.io) and **iTunes from Apple's site** (not the Microsoft
   Store version).
2. Plug your iPhone into the PC with a cable.
3. Open Sideloadly, drag in `DeadHall.ipa`, enter your Apple ID.
4. **Turn off "Use automatic bundle ID"** and set a fixed Bundle Identifier (anything unique,
   e.g. `com.yourname.deadhall`). Keep the same one for future updates.
5. Click Start. If your Apple ID uses two-factor auth, generate an **app-specific password**
   at appleid.apple.com and use that.
6. On the iPhone: **Settings -> General -> VPN & Device Management**, trust your developer cert.
7. If the watch app doesn't appear on the watch by itself, open the **Watch app** on the iPhone,
   scroll to **DeadHall**, and tap **Install**.

### Heads-up / known risks
- **7-day expiry.** With a free Apple ID the app stops working after 7 days — just re-run
  Sideloadly to refresh it. A paid Apple Developer account ($99/yr) makes it last a year.
- **The watch-app-stripping gotcha.** Sometimes Sideloadly installs only the iPhone app and
  strips the watch app (look for "Watch apps will be stripped" in its log). If that happens,
  the only reliable fix is building straight to the watch from Xcode on a Mac — so this is the
  step most likely to need a borrowed Mac. The game itself is fine; it's purely an install quirk.

---

## Tuning the game
All the knobs — move speed, fire rate, damage, enemy speed, fog distance, wave size — live at
the top of `DeadHall Watch App/GameEngine.swift` in the `Tune` enum and the `startNextWave`
function. Change a number, rebuild, done.

## Project layout
```
DeadHall/
  project.yml                     # XcodeGen config (generates the .xcodeproj)
  .github/workflows/build.yml     # the free Mac build
  HostApp/                        # tiny iPhone companion app
  DeadHall Watch App/             # the game
    DeadHallApp.swift             # app entry
    ContentView.swift             # renderer + controls + HUD
    GameEngine.swift              # raycaster, enemies, waves, combat
    Haptics.swift                 # taptic feedback
```

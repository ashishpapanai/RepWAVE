# RepWave · cross-platform developer edition

Open Directory.html in a browser to search 585 entries offline. Use the filters to see movement groups, cues, substitutions and suggested detector parameters. The original waveform simulator is simulator.html.

## Web app (no watch or install needed)

index.html is the landing page and app.html the browser version for people who don't use the phone or watch apps. Serve the repository root over HTTPS (GitHub Pages works) or locally with `python3 -m http.server 8000`, then open it on a phone. It runs offline after the first visit and can be installed to the home screen.

- **Coach**: describe an exercise in plain words. The same keyword search as the iPhone app runs in web/search.js. When 2–9 exercises match, the optional on-device model picks one by number under a one-digit grammar. The model is Qwen2.5 0.5B Instruct Q4_K_M (about 491 MB), run by [wllama](https://github.com/ngxson/wllama) 3.13.0 in WebAssembly. Only catalog text is shown. **Build a session** picks 3–6 exercises for the muscles you tap (or a preset such as Push, Pull or Recovered), your equipment, time and sets.
- **Train**: counts reps with the phone's motion sensor using the same detector as Zepp/page/counter.js, or by tapping. **The phone must be strapped on**, using an armband on the forearm of the moving arm (upper arm or chest for squats and lunges). The page shows a placement tip for each exercise. Hands-free flow:
  1. Tap Start set. A 3 s countdown gives you time to strap the phone on.
  2. The set ends by itself 8 s after the last rep.
  3. The review saves itself after 5 s, keeping the last kg for that exercise. Touch it to edit instead.
  4. Rest runs (45 s to 2 min), then the next set of the session starts by itself.

  One tap can run a whole session. Reps can also be spoken aloud.
- **My plan**: saved exercises, routines and weekly reminders. Notifications are asked for only when you tap Allow, and they fire while RepWave is open or installed. Each reminder also exports to your own calendar app (.ics with an alert) for when RepWave is closed. No push server is involved.
- **Log**: history, weekly stats, a 14-day volume chart, estimated one-rep maxes and an **estimated muscle recovery** view. Recovery adds fatigue for each set's primary (and half for secondary) muscles, weighted by RPE, and it fades over 48–72 h. It is a heuristic, not a medical measure. **Share a workout** copies or shares a text summary, saves a .tcx file, or **uploads straight to Strava** as Weight Training. With the site's shared Strava app configured (Server/README.md: a stateless token relay plus Strava's app review), anyone connects with one tap; otherwise people can connect their own free Strava API app (strava.com/settings/api, callback domain = the site's host). Its Client ID, secret and tokens stay in your browser, are left out of backups and are removed by Disconnect or Delete everything.
- **Your data**: there are no accounts, servers or analytics. Everything is in this browser's localStorage, using the `repwave` key shared with simulator.html plus `repwave.web` and `repwave.plan`. **Save backup** hands a JSON file to the system share sheet (iCloud Drive, Google Drive, Files, email) or a save dialog on desktop. **Restore backup** and **Delete everything** are on the same card, and the app warns when there is data but no backup in the last 7 days.

### Android

Download `repwave.apk` from the website's Home page (or the [android release](https://github.com/ashishpapanai/RepWAVE/releases/tag/android)) and open it; allow installing from your browser when asked. The app is a Capacitor shell around the live site, so web updates reach it without a new APK. `.github/workflows/android.yml` rebuilds and re-signs it when `Android/` changes; each build has a higher version code and the same signing key, so it installs over the previous one and keeps your data. The signing key lives in the repository secrets `ANDROID_KEYSTORE_B64` and `ANDROID_KEYSTORE_PASSWORD`, with a local backup that must not be lost (losing it means users must uninstall to update).

### Progress and session tools

- **Personal bests**: a cheer when a set beats your heaviest weight, estimated 1RM, or reps at a weight. Tap an exercise in the Log for a chart of your best set per workout, all-time bests and recent workouts.
- **Plans**: rest time per exercise, two warm-up sets (about 50% and 70%, kept out of volume, bests and recovery), and supersets that alternate set by set. A whole session runs hands-free on the phone or Apple Watch.
- **Barbell plates** per side for the suggested weight.
- **Body weight** from Apple Health, Health Connect or typed in, with a 30-day trend; it keeps suggested weights current.
- **Backup**: the web app exports a file; the iPhone saves a backup to Files or iCloud Drive and restores it without duplicates.
- **Widgets**: an Android home screen widget and a Wear OS complication (readiness, streak, this week). The iPhone widget and Apple Watch complication are built with `WIDGETS=1 bash Apple/install.sh`; they need an App Group, which a free Apple account can't sign.

### Watches

Both phone apps work the same way with a watch. Tap **Start on watch** on the phone (on Android it's on Train; on iPhone it's on Exercises, Coach plan rows and catalog details). RepWave opens on the watch and starts the set. While you lift, the phone shows a live banner with reps and heart rate, and the saved sets land in the phone's log.

- **Apple Watch:** installed together with the iPhone app (`Apple/install.sh`).
- **Wear OS** (Pixel Watch, Galaxy Watch and others): download `repwave-wear.apk` from the [android release](https://github.com/ashishpapanai/RepWAVE/releases/tag/android). Turn on Developer options and Wireless debugging on the watch, then run `adb pair <ip:port>`, `adb connect <ip:port>` and `adb install repwave-wear.apk`. It is signed with the phone app's key, which Wear OS requires before the two can talk. Source: `Android/wear`, with the phone side in `Android/plugins/wear-link`.
- **Fitbit** trackers can't run third-party apps, so there is no RepWave screen on them. Sleep, resting heart rate and HRV from Fitbit reach the Android app through Health Connect and feed recovery.

### AI sessions and swaps

- **Build with AI**: describe the session ("upper body, go easy on my shoulders"). The model picks the exercises, order, sets and reps from a shortlist of catalog exercises that fit your equipment; recovering muscles are flagged to it. Code only checks the answer (real exercises, sensible reps, fits your time).
- **Swap**: on any planned or queued exercise. Pick from same-muscle alternatives (tap a thumbnail to see the movement), or give a reason and let the AI rank them.
- **Models**: Standard (Qwen2.5 0.5B, 491 MB) or Large (Qwen2.5 1.5B, 1.1 GB) run in the browser via wllama, multi-threaded once the service worker adds cross-origin isolation headers. Or use Claude or GPT with your own API key (kept in this browser, excluded from backups; only the request and numbered list are sent).
- **iPhone (Coach tab)**: Apple Intelligence when available (iOS 26, iPhone 15 Pro and later), Qwen Standard / Large / XL (Qwen3 4B, 2.5 GB, offered on 6 GB+ iPhones), or Claude / GPT with a Keychain-stored key. Plans can be sent to the watch library.
All models answer through a grammar or JSON schema of catalog numbers, so they can't invent exercises.

Data/build.py writes web/data.js. Run `node Tests/web.mjs`, `node Tests/strava.mjs` and `node Tests/ai-plan.mjs` to check the JavaScript search against the C++ fixture cases, plus the recovery and Strava export logic.

All three browser pages share web/theme.css (dark telemetry theme, system fonts only, no CDN).

## Platform setup

- **Apple** — See Apple/README.md. Generate the project with Apple/setup.sh from a Mac. The catalog tab on iPhone and All exercises on watchOS work without downloading the assistant. The separate phone-managed shortcuts list uses WatchConnectivity. Qwen, Claude, GPT and raw motion transfer are iPhone companion features. A manual entry skips HealthKit and has no trace.
- **Android phone and Wear OS** — Open Android in Android Studio with JDK 17, Android SDK 35 and Gradle 8.9, or run `gradle assemblePhoneDebug assembleWearDebug` there. The separate test APKs use the same application ID on different devices. For a test device with ADB enabled, run `adb -s SERIAL install -r RepWave-Wear.apk` for the watch or substitute RepWave-Phone.apk for the phone. The supplied APKs were built with ECJ, D8, AAPT2 and Android SDK 35 and signed with a disposable test key. Rebuilding with another key requires uninstalling the old build, which erases local data. Export before replacing it. Android requests 50 Hz linear acceleration, with gravity estimation if the device provides only raw acceleration. The phone measures its own motion. Sets end when the activity pauses, or by themselves 8 s after the last rep. A sensor set then saves after 5 s, reusing the last kg and RPE for that exercise, unless you touch the review. Keep the app visible. The two apps work independently. Share CSV text depends on an installed share target.
- **Amazfit** — Zepp OS API 3.0+ round GTR 4 and original Balance targets. The ZAB is a development bundle. Use Zepp developer tools with the Zepp folder, substitute your registered app ID in app.json, then use Zeus CLI 1.10.3 and the device simulator or development bridge. Do not treat the sample ID as a store registration. The watch uses local storage for the latest 30 sets. The compact catalog includes names, thresholds, cooldowns and profiles. Use ±20 and ±1 to navigate, then start. A set ends 8 s after the last rep and saves itself after 5 s unless you press ±1 or Discard. Load and RPE are unset. Sensor frequency is device-dependent. Keep the app open while recording. There is no Zepp phone service or cloud sync.
- **New devices** — Adapt an accelerometer to monotonic seconds and gravity-removed g. See Apple/Watch/Detector.swift, Android/src/main/java/org/repwave/Counter.java and Zepp/page/counter.js. The detector uses rolling axis energy, smoothing, a positive peak released below 55% of threshold and a cooldown. Zepp adapts smoothing to delivered intervals and converts cm/s² to g. Gravity estimation can mistake wrist rotation for a rep. Log sets with UTC timestamp, exercise, reps, weight_kg and rpe. Missing optional values remain blank or null.

## Catalog and limits

Data/strength.json is the strength subset of [Free Exercise DB](https://github.com/yuhonas/free-exercise-db), 584 entries from dist/exercises.json. Its start and end photos are resized to web/img/<id>/{0,1}.webp (11 MB, public domain) and looped in the web app like a GIF; they load only when an exercise is opened and are cached for offline use. See Data/UNLICENSE. RepWave adds Standing band curl. Source links identify the dataset, not clinical endorsement. Two entries (Iron Cross and Side Jackknife) lack source instructions. Some source equipment labels omit accessories. The catalog has no professional review.

Run `python3 Data/build.py` from the root to regenerate Apple JSON, the C++ search table, Android assets, compact Zepp rows, web/data.js and Directory.html. Motion patterns and common mistakes are assigned by movement group. Related lifts rank shared muscles and mechanics. A higher difficulty suggestion appears when a similar candidate is available. These are heuristic suggestions, not individual coaching or an automatic progression plan.

Select the exercise before each set. No trained exercise recognition is included. The 416 estimated entries use five motion profiles. The other 169 default to manual entry because motion can be inconsistent or the wrist can be stationary. Try sensor anyway allows experiments on these movements. A watch cannot count an immobile wrist reliably. A unilateral set can count only movement of the worn arm. Record one side at a time. Correct every count before saving.

## Verification

- Run `node Tests/web.mjs` for the web search port.
- Run `node Tests/trace.mjs` to compare all catalogs and check synthetic linear and raw traces. For Java run `javac -d /tmp/reps Android/src/main/java/org/repwave/Counter.java Tests/Trace.java && java -cp /tmp/reps Trace`.
- Run `python Tests/directory.py` with Playwright and Chromium. See Apple/README.md for C++ and Swift fixtures.
- On real hardware compare manually labeled sets at different tempos and wrists, including rest, interruptions, orientation changes and partial movements. Test slow sets and verify data retention after restart. No physical-watch accuracy estimates are available. Apple sources have only been syntax checked. Android packages and Zepp development bundles have been built but not exercised on devices.

## Original simulator

# RepWave
Open simulator.html in a browser or serve locally with python -m http.server 8000. No external dependencies. PolyForm Noncommercial 1.0.0 license.

Exercise presets change tempo and primary axis of a synthetic 50 Hz signal. The detector selects the highest variance axis over the full trace, applies exponential smoothing and confirms each positive peak after the signal drops below 55% of threshold. Cooldown is measured between peak samples. Replay uses that preselected axis. No real sensor validation.

Review or edit reps before logging. Browser storage is tied to the origin and may be temporary for local files. Export regularly. CSV and the local JSON array use the fields in sample.csv (UTC ISO timestamp, exercise name, positive integer reps, nonnegative kilograms, RPE 1–10 in half steps). Exports include only set summaries.

Run python test.py with Python Playwright and /usr/bin/chromium installed.

## Heart rate and HRV

- **Apple Watch**: live heart rate during the workout, average and peak per set (shown in the iPhone log), and the workout's duration and average heart rate when you finish.
- **Readiness and recovery**: on iPhone (Apple Health) and Android (Health Connect), RepWave reads HRV, resting heart rate, sleep and workouts from other apps (web/hrv.js, Apple/Phone/Heart.swift). HRV and resting heart rate are compared with your previous 30 days, last night's sleep with your usual; worse than usual lowers the readiness score on Home. Runs, rides, swims and other workouts count toward muscle recovery. Read on the device only. General wellness guidance, not a medical measurement.

- **Catalog demos**: start and end photos loop like a GIF in the web catalog, the app and the iPhone catalog (bundled, offline).

## Free, with optional support

Every feature is free on every platform. Set `supportUrl` in web/config.js (Ko-fi, Buy Me a Coffee, GitHub Sponsors or a pay-what-you-want page) to show a small, dismissible "Support RepWave" note on Home after 20 sets.

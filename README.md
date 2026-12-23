# Repwave · cross-platform developer edition

Open Directory.html in a browser to search 585 entries offline. Use the filters to see movement groups, cues, substitutions and suggested detector parameters. The original waveform simulator is index.html.

## Platform setup

- **Apple** — See Apple/README.md. Generate the project with Apple/setup.sh from a Mac. The catalog tab on iPhone and All exercises on watchOS work without downloading the assistant. The separate phone-managed shortcuts list uses WatchConnectivity. Qwen, Claude, GPT and raw motion transfer are iPhone companion features. A manual entry skips HealthKit and has no trace.
- **Android phone and Wear OS** — Open Android in Android Studio with JDK 17, Android SDK 35 and Gradle 8.9, or run `gradle assemblePhoneDebug assembleWearDebug` there. The separate test APKs use the same application ID on different devices. For a test device with ADB enabled, run `adb -s SERIAL install -r Repwave-Wear.apk` for the watch or substitute Repwave-Phone.apk for the phone. The supplied APKs were built with ECJ, D8, AAPT2 and Android SDK 35 and signed with a disposable test key. Rebuilding with another key requires uninstalling the old build, which erases local data. Export before replacing it. Android requests 50 Hz linear acceleration, with gravity estimation if the device provides only raw acceleration. The phone measures its own motion. Sets end when the activity pauses, so keep it visible and review before switching screens. The two apps work independently. Share CSV text depends on an installed share target.
- **Amazfit** — Zepp OS API 3.0+ round GTR 4 and original Balance targets. The ZAB is a development bundle. Use Zepp developer tools with the Zepp folder, substitute your registered app ID in app.json, then use Zeus CLI 1.10.3 and the device simulator or development bridge. Do not treat the sample ID as a store registration. The watch uses local storage for the latest 30 sets. The compact catalog includes names, thresholds, cooldowns and profiles. Use ±20 and ±1 to navigate, then start, end, correct and save. Load and RPE are unset. Sensor frequency is device-dependent. Keep the app open while recording. There is no Zepp phone service or cloud sync.
- **New devices** — Adapt an accelerometer to monotonic seconds and gravity-removed g. See Apple/Watch/Detector.swift, Android/src/main/java/org/repwave/Counter.java and Zepp/page/counter.js. The detector uses rolling axis energy, smoothing, a positive peak released below 55% of threshold and a cooldown. Zepp adapts smoothing to delivered intervals and converts cm/s² to g. Gravity estimation can mistake wrist rotation for a rep. Log sets with UTC timestamp, exercise, reps, weight_kg and rpe. Missing optional values remain blank or null.

## Catalog and limits

Data/strength.json is the strength subset of [Free Exercise DB](https://github.com/yuhonas/free-exercise-db), 584 entries from dist/exercises.json excluding image references. See Data/UNLICENSE. Repwave adds Standing band curl. Source links identify the dataset, not clinical endorsement. Two entries (Iron Cross and Side Jackknife) lack source instructions. Some source equipment labels omit accessories. The catalog has no professional review.

Run `python3 Data/build.py` from the root to regenerate Apple JSON, the C++ search table, Android assets, compact Zepp rows and Directory.html. Motion patterns and common mistakes are assigned by movement group. Related lifts rank shared muscles and mechanics. A higher difficulty suggestion appears when a similar candidate is available. These are heuristic suggestions, not individual coaching or an automatic progression plan.

Select the exercise before each set. No trained exercise recognition is included. The 416 estimated entries use five motion profiles. The other 169 default to manual entry because motion can be inconsistent or the wrist can be stationary. Try sensor anyway allows experiments on these movements. A watch cannot count an immobile wrist reliably. A unilateral set can count only movement of the worn arm. Record one side at a time. Correct every count before saving.

## Verification

- Run `node Tests/trace.mjs` to compare all catalogs and check synthetic linear and raw traces. For Java run `javac -d /tmp/reps Android/src/main/java/org/repwave/Counter.java Tests/Trace.java && java -cp /tmp/reps Trace`.
- Run `python Tests/directory.py` with Playwright and Chromium. See Apple/README.md for C++ and Swift fixtures.
- On real hardware compare manually labeled sets at different tempos and wrists, including rest, interruptions, orientation changes and partial movements. Test slow sets and verify data retention after restart. No physical-watch accuracy estimates are available. Apple sources have only been syntax checked. Android packages and Zepp development bundles have been built but not exercised on devices.

## Original simulator

# Repwave
Open index.html in a browser or serve locally with python -m http.server 8000. No external dependencies. PolyForm Noncommercial 1.0.0 license.

Exercise presets change tempo and primary axis of a synthetic 50 Hz signal. The detector selects the highest variance axis over the full trace, applies exponential smoothing and confirms each positive peak after the signal drops below 55% of threshold. Cooldown is measured between peak samples. Replay uses that preselected axis. No real sensor validation.

Review or edit reps before logging. Browser storage is tied to the origin and may be temporary for local files. Export regularly. CSV and the local JSON array use the fields in sample.csv (UTC ISO timestamp, exercise name, positive integer reps, nonnegative kilograms, RPE 1–10 in half steps). Exports include only set summaries.

Run python test.py with Python Playwright and /usr/bin/chromium installed.

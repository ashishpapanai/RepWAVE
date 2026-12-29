# RepWave for Apple Watch and iPhone

## Quick install on your own iPhone and Apple Watch

1. Xcode > Settings > Accounts: add your Apple ID (a free account works; free installs expire after 7 days).
2. Connect the iPhone by cable, unlock it, tap Trust, and turn on Settings > Privacy & Security > Developer Mode.
3. Run `bash install.sh`. It downloads the framework if needed, signs with your team, gives the app a bundle ID unique to you and installs it.
4. On the iPhone trust the developer under Settings > General > VPN & Device Management. The watch app installs from the Watch app (My Watch > RepWave).


## Install from source
1. On a Mac with Xcode 26 or newer, install the watchOS SDK and XcodeGen (brew install xcodegen).
2. In this Apple folder change APP_PREFIX in project.yml to a unique reverse-domain identifier. Run `bash setup.sh` (downloads and verifies the llama.cpp b6000 XCFramework, then runs XcodeGen) then `open Repwave.xcodeproj`.
3. Select your development team for both targets. Check the watch target has HealthKit and Background Modes → Workout processing, and the phone embeds RepwaveWatch. Provisioning must support HealthKit. The generated project is disposable, so keep configuration changes in project.yml.
4. Pair an iOS 18+ phone and compatible watch running watchOS 11 or later. Enable Developer Mode. Run RepWave on the phone and RepwaveWatch on the watch. Open both apps. The simulator cannot validate real wrist sensing or paired background transfers.
5. Choose the assistant under Exercises. Manual entry remains available with no downloads or keys.

## Assistant choices
- Qwen is the default each launch. A single catalog match works without downloading any weights. For multiple matches, tap Download Qwen once on Wi-Fi, leave the app open and allow space for the 491 MB file. The app verifies the SHA-256 digest of the official [Qwen2.5 0.5B Instruct GGUF](https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF) Q4_K_M release. After installation, generation works offline on the phone CPU. Remove model frees the storage. The small model can misunderstand exercises or give incorrect cues. Review every field. Speed and peak memory vary by device.
- GPT uses OpenAI Chat Completions with JSON mode. Claude uses Anthropic Messages. Select the provider and save your own API key. Model IDs are editable if your account uses a different compatible model. API usage may be billed separately from chat subscriptions. Keys are stored separately in the unlocked device-only Keychain. Use a limited project key, monitor spend and revoke it at the provider if compromised. Removing a saved key clears the local copy only. Never distribute developer credentials with the app.
- Sending a cloud prompt transmits the typed text and drafting instructions directly to the chosen provider under its data policies. Avoid sensitive information. There is no automatic cloud fallback. Only approved exercises sync to the watch. Model files, keys and prompts are excluded from watch sync.

## Assistant checks
Test offline after the initial download, then remove and reinstall the model. Check separate key replacement and deletion for both providers, invalid credentials, network failure and an available model ID. Confirm an unsuccessful draft leaves the manual fields intact. Real provider calls require your account and may cost money.

The C++ fixture Tests/inference.cpp accepts a model path and a plain exercise request. Compile it alongside Phone/Inference.cpp with the b6000 llama.cpp headers and library for a desktop smoke test. The model weights and framework are downloaded separately. See llama-LICENSE.txt for the inference runtime license.

## Try it
Enter “standing arm exercise with a resistance band” on iPhone, draft, review the name and cue, then save. Use Retry sync if the watch installation was pending. The full 585-entry catalog is bundled on each device. The phone owns the separate shortcut list and sends its latest snapshot via WatchConnectivity. Keep the library small as application context size is limited. The assistant does not identify motions or train a model.

Select an exercise on the watch. Set the positive acceleration threshold, start, authorize workout and motion access, and wait for the counter. The set ends by itself 6 to 8 s after the last rep, with a haptic on each rep, or tap End set. In review, kg and RPE carry over from your last set of that exercise, and the set saves itself after 5 s unless you press − or +. The first set of an exercise waits for a tap, so a guessed RPE is never saved. A 60 s rest follows (stored as `restSeconds`) with a haptic at 3 s, then the next set starts by itself. Use Start now or Stop session to change that. HealthKit keeps the workout session active during a set. No finished workout is written to Apple Health. Each set ends its session. The app keeps unsaved samples in memory, with a ten minute limit checked on motion callbacks. Leaving the app or a crash before saving can lose a set.

On the phone, Log exports all sets as a CSV. To send one set's motion, open the workout in Log and tap Share motion of a set: the file has the motion, exercise, rep count and recording device, but no heart rate, weight, effort or date. Sets counted with the iPhone strapped on are recorded too. The summary and trace arrive separately and can take time. Watch History → Resend retries both, with UUID deduplication. No automatic deletion or cloud service is implemented. Both devices retain files in their app Documents directories, subject to OS backups. Treat exported files as private. Export before uninstalling.

## Data and verification
Each set-UUID.json contains id, timestamp (UTC ISO 8601), exercise, reps, weight_kg and rpe. The matching motion-UUID.csv contains device uptime in seconds, gravity-removed acceleration in g (the counter itself uses gravity + this), rotation rates in rad/s and, in sets recorded since 29 December 2026, gravity in g. Match by UUID before combining data. The workout CSV keeps the original five columns. The model does not receive history or motion files.

Run `xcrun swiftc Phone/MotionFile.swift Tests/motion/main.swift -o /tmp/repwave-motion && /tmp/repwave-motion` to check the shared motion file. Run `xcrun swiftc Shared/Detector.swift Tests/main.swift -o /tmp/repwave-tests && /tmp/repwave-tests` on macOS. The fixtures expect eight peaks along each axis and zero at rest. The watch uses rolling filtered energy for axis selection, exponential smoothing (0.2), a 55% release threshold and a profile-specific cooldown (0.8 s for custom exercises). Slow movements may need a lower threshold. Counts are estimates.

Before relying on results, try 8 manually counted reps, lower the wrist halfway through and check that timestamps continue around 20 ms apart in the exported trace. Compare corrected and observed counts across wrist orientations. Check denied permissions, interrupted sessions, offline saves, resend without duplicate rows, and a custom name containing a comma. Test drafting in airplane mode after model download. No device accuracy or screen-off behavior has been verified here.

## Local exercise knowledge base
Shared/Exercises.json contains the 585-entry catalog. Phone/Expanded.inc provides searchable C++ records. Phone/Catalog.hpp also keeps 24 priority templates for common requests. Exact titles are checked first, followed by priority templates and then wider search. They have not been independently reviewed by a trainer. Each entry has a name, English search tags and a brief cue. No workout history or user edits are used to expand the catalog.

The search requires a recognized movement or muscle. It checks recognized equipment and position tags, handles simple exclusions such as “without a bench”, and skips some medical terms. Unknown words can be ignored. Complex constraints, injuries and suitability need human review. For 2–9 matches Qwen sees only the request and candidate names. A grammar permits one digit, with zero meaning abstain. The app copies the chosen name and cue verbatim. Missing, too broad or rejected matches leave existing form fields unchanged. Cloud providers still generate independent drafts.

To extend the catalog, edit Data/build.py at repository level and regenerate the platform files. Check tag collisions and update the displayed count. From Apple run `c++ -std=c++17 Tests/catalog.cpp -o /tmp/catalog && /tmp/catalog`. Check the model separately with the inference fixture, for example “standing dumbbell shoulder exercise”.

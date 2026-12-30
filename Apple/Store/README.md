# RepWave on the App Store

`appstore.sh` builds a separate App Store version from the same code. It differs from `install.sh` in one way:
instead of operating Strava's website, it exports the workout file, text and picture for you to upload.

```
bash Apple/appstore.sh check         # build and check, unsigned, nothing sent
bash Apple/appstore.sh upload 1.0    # sign and upload to TestFlight
bash Apple/appstore.sh testflight 1.0 # the same with direct Strava posting, for testers only: don't submit it
```

## Once, before the first upload

1. **Privacy policy online:** `privacy.html` must be live at https://ashishpapanai.github.io/RepWAVE/privacy.html.
2. **App ID:** at developer.apple.com > Certificates, Identifiers & Profiles > Identifiers, add the App ID
   `io.github.ashishpapanai.repwave` with HealthKit ticked. It can't be changed after the first upload.
3. **App Store Connect:** accept the agreements, then Apps > + > New App: iOS, the name below, English, that app ID,
   SKU `repwave`.
4. **Trader status:** answer the EU question under Business. This is your own legal declaration.

## Every update

1. `bash Apple/appstore.sh upload 1.1` with a new version number.
2. Try the build from TestFlight on your iPhone and Watch.
3. In App Store Connect: + Version, fill in What's New, choose the build, Submit for Review.

## Store text

**Name** (30 max): RepWave
**Subtitle** (30 max): Rep counter and gym log
**Category:** Health & Fitness
**Privacy policy:** https://ashishpapanai.github.io/RepWAVE/privacy.html
**Support:** https://github.com/ashishpapanai/RepWAVE/issues
**Marketing:** https://ashishpapanai.github.io/RepWAVE/
**Copyright:** 2026 Ashish Papanai

**Keywords** (100 max):
strength,workout,tracker,weight,lifting,reps,sets,planner,recovery,muscle,bodybuilding,fitness,watch

**Promotional text** (170 max):
Strap in, lift, and let your Apple Watch count. RepWave logs your sets, plans your next session and keeps your training data on your devices.

**Description:**

RepWave counts your reps from the motion of your arm and logs your sets, on Apple Watch or on an iPhone strapped to your arm.

COUNT AND LOG
• Automatic rep counting for many exercises, with a quick check before each set is saved
• Tap to count when the wrist barely moves, such as leg press
• Rest timer, weight and effort carried over from your last set
• Heart rate and active calories on Apple Watch

PLAN
• Build a session from your muscles, equipment and time
• See which muscles have recovered
• Swap any exercise for one that fits your equipment
• Optional AI: Apple Intelligence, a downloadable model that runs offline, or your own Claude or OpenAI key

REVIEW
• A muscle map, totals and estimated 1-rep max for your workouts
• 585 exercises with cues, most with photos
• Export as an image, text, CSV or a .fit workout file

PRIVATE BY DESIGN
No account, no ads, no analytics. Your workouts stay on your devices unless you share them. With your permission, RepWave reads sleep, heart rate variability, resting heart rate, workouts and body weight from Apple Health to estimate recovery, and saves your strength workouts there.

Rep counting is an estimate and works better for some exercises, such as curls and lateral raises, than for others, such as presses. Check the count before saving. RepWave is not a medical device and does not give medical advice.

## App privacy answers

- **Tracking:** No.
- **Data collected:** Other User Content, for App Functionality, linked to the user, not used for tracking. This is the
  careful answer for the optional Claude/GPT feature: the typed request goes to the provider under the user's own key.
- **Everything else** (health, fitness, location, contacts, identifiers, usage): not collected. It stays on the device.

## Other answers

- **Encryption:** already answered in the app (`ITSAppUsesNonExemptEncryption` = false: only Apple's own HTTPS).
- **Age rating:** answer the questionnaire truthfully. The parts that apply are health or wellness topics, and optional
  AI text generation.
- **Regulated medical device:** No.
- **Content rights:** exercise photos and data come from Free Exercise DB (public domain, see `Data/UNLICENSE`).

## Notes for App Review

> No account or login is needed. The app works fully without any AI key.
>
> Rep counting needs movement: on Apple Watch choose Biceps curl, tap Start and move your forearm as in a curl. The set
> ends by itself 6 to 8 seconds after the last rep. Without a watch, choose an exercise under Exercises on iPhone and hold the phone in the hand.
>
> HealthKit: the iPhone app reads HRV, resting heart rate, sleep, workouts and body weight for the recovery estimate on
> the Home tab. The Watch app runs a strength workout session and saves it to Apple Health.
>
> AI: before the first request to Anthropic or OpenAI, the app shows a consent dialog naming the company and the data.
> This only appears after a user adds their own API key under Coach. On-device models need no consent dialog.

## Screenshots

- **Apple Watch:** ready in `screenshots/` (368 × 448).
- **iPhone:** ready in `screenshots/` (6.9-inch, 1320 × 2868), numbered in upload order. Taken in the simulator with
  made-up workouts.

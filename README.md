<p align="center">
  <img src="web/icon-512.png" width="96" alt="RepWave icon">
</p>

<h1 align="center">RepWave</h1>

<p align="center"><b>A strength coach on your wrist. Private, with public source code, and free to build yourself.</b></p>

<p align="center">
  <a href="https://ashishpapanai.github.io/RepWAVE/">Website</a> ·
  <a href="https://ashishpapanai.github.io/RepWAVE/app.html">Open the web app</a> ·
  <a href="https://github.com/ashishpapanai/RepWAVE/releases/download/android/repwave.apk">Get it for Android</a> ·
  <a href="https://github.com/ashishpapanai/RepWAVE/wiki">Docs</a>
</p>

<p align="center">
  <img src="web/landing/ios-home.webp" width="200" alt="Home: readiness and body signals">
  <img src="web/landing/android-coach.webp" width="200" alt="Coach: pick muscles and build a session">
  <img src="web/landing/watch-counting.webp" width="170" alt="Watch: counting reps">
</p>

## Why RepWave

- **Counts your reps, hands-free.** Wear an Apple Watch, Wear OS or Amazfit watch, or strap your phone to your arm. Each set ends when you stop, saves itself, and the next one starts after rest.
- **Plans around your recovery.** Pick muscles for a smart plan, or describe your day and let AI build it. It knows which muscles are fresh and reads your HRV, resting heart rate and sleep.
- **An AI coach that runs on your phone.** On-device models, or your own Claude or GPT key. It can only choose from 585 real exercises.
- **Progress you can see.** Workouts as sessions, personal bests, charts, smart weights, warm-ups, supersets and plate math.
- **Share anywhere.** Strava, Apple Health, Health Connect, or a story image with the muscles you worked.
- **Yours alone.** No account, no server, no tracking. Your workouts stay on your devices.

## Get it

| Platform | How |
|---|---|
| Any browser | [Open the web app](https://ashishpapanai.github.io/RepWAVE/app.html). It works offline and installs to your home screen. |
| Android | [repwave.apk](https://github.com/ashishpapanai/RepWAVE/releases/download/android/repwave.apk) |
| Wear OS | [repwave-wear.apk](https://github.com/ashishpapanai/RepWAVE/releases/download/android/repwave-wear.apk) ([install guide](https://github.com/ashishpapanai/RepWAVE/wiki/Android-and-Wear-OS)) |
| iPhone + Apple Watch | [Join the free beta](https://testflight.apple.com/join/5JxVjXsz) in TestFlight (opens once Apple approves the first version), or [build it yourself](https://github.com/ashishpapanai/RepWAVE/wiki/Apple-Watch-and-iPhone). |
| iPhone, with direct Strava posting | [repwave.ipa](https://github.com/ashishpapanai/RepWAVE/releases/download/ios/repwave.ipa) ([how to install](https://github.com/ashishpapanai/RepWAVE/releases/tag/ios)). Needs a computer and signing again every 7 days. No Apple Watch app. |
| Amazfit | [Developer build](https://github.com/ashishpapanai/RepWAVE/wiki/Amazfit-Zepp-OS) |

## Price

Free everywhere: the web app, the apps you build yourself from this repository, and the App Store and Google Play versions (planned). All updates included. No subscription, no ads.

## Learn more

The [blog](https://ashishpapanai.github.io/RepWAVE/blog/) has engineering notes on the [rep counter](https://ashishpapanai.github.io/RepWAVE/blog/rep-counting.html), the training models, FIT files and exercise recognition. The [wiki](https://github.com/ashishpapanai/RepWAVE/wiki) has the details:
- [Getting started](https://github.com/ashishpapanai/RepWAVE/wiki/Getting-Started)
- [Web app](https://github.com/ashishpapanai/RepWAVE/wiki/Web-App)
- [Sessions and progress](https://github.com/ashishpapanai/RepWAVE/wiki/Sessions-and-Progress)
- [Health and readiness](https://github.com/ashishpapanai/RepWAVE/wiki/Health-and-Readiness)
- [Sharing and Strava](https://github.com/ashishpapanai/RepWAVE/wiki/Sharing-and-Strava)
- [How reps are counted](https://github.com/ashishpapanai/RepWAVE/wiki/Rep-Detection-Algorithm)
- [Privacy](https://github.com/ashishpapanai/RepWAVE/wiki/Privacy-and-Your-Data)
- [Testing](https://github.com/ashishpapanai/RepWAVE/wiki/Testing-and-Verification)

## Questions, ideas and bugs

Ask questions and share ideas in [Discussions](https://github.com/ashishpapanai/RepWAVE/discussions). For a wrong rep count, a bug or a request, [open an issue](https://github.com/ashishpapanai/RepWAVE/issues/new/choose). Both are public, so leave out health data and API keys.

## Run it from source

```bash
git clone https://github.com/ashishpapanai/RepWAVE.git && cd RepWAVE
python3 -m http.server 8000            # http://localhost:8000/app.html
for t in Tests/*.mjs; do node $t; done # tests
bash Apple/install.sh                  # iPhone + Apple Watch (Mac, Xcode, XcodeGen)
```

Contributions are welcome: see [Contributing](CONTRIBUTING.md). You can show an optional, dismissible support link by setting `supportUrl` in `web/config.js`.

Rep counts and readiness are estimates for general fitness, not medical advice.

## License

Code: [PolyForm Noncommercial 1.0.0](LICENSE). You may use, change and share it for any noncommercial purpose. Commercial use needs permission: [open an issue](https://github.com/ashishpapanai/RepWAVE/issues). Copies obtained before 28 December 2026 were released under Apache-2.0. llama.cpp: [MIT](Apple/llama-LICENSE.txt). Exercise data and photos: public domain, from [Free Exercise DB](https://github.com/yuhonas/free-exercise-db).

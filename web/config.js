// Site settings for the hosted web app. Leave stravaClientId empty to offer only "use your own Strava app".
// After deploying Server/strava-worker.js, set the shared Strava app's Client ID (public, not secret)
// and the worker URL here. See Server/README.md.
export default {
  stravaClientId: '',
  stravaTokenUrl: '',
  // Optional "Support RepWave" link (e.g. a Ko-fi, Buy Me a Coffee, GitHub Sponsors or a Lemon Squeezy
  // pay-what-you-want page). Leave empty and no support note is shown.
  supportUrl: '',
}

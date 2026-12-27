// Site settings for the hosted web app. Leave stravaClientId empty to offer only "use your own Strava app".
// After deploying Server/strava-worker.js, set the shared Strava app's Client ID (public, not secret)
// and the worker URL here. See Server/README.md.
export default {
  stravaClientId: '',
  stravaTokenUrl: '',
  // Paid downloads (Android app only; the website stays free). From your Lemon Squeezy dashboard:
  // the store ID, the €5 lifetime product's ID, and that product's checkout link. All public, not secrets.
  // Leave empty and the app stays free with no trial.
  lemonStoreId: '',
  lemonProductId: '',
  lemonCheckoutUrl: '',
}

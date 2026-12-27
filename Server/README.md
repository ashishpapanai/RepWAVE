# One-tap Strava for everyone

The web app can connect anyone's Strava with one tap through a shared "Repwave" Strava app.
Strava requires the app secret to stay server-side, so this folder holds a tiny relay that only swaps
OAuth codes and refresh tokens. It stores nothing, logs nothing, and never sees workouts: uploads go
straight from the person's browser to Strava with their own token, which stays on their device.

## Set up (once)

1. **Create the Strava app** at https://www.strava.com/settings/api (the account that owns it is the app owner).
   Authorization Callback Domain: `ashishpapanai.github.io`. Use the "Connect with Strava" and
   "Compatible with Strava" brand rules from https://developers.strava.com/guidelines/.
2. **Deploy the relay** (free Cloudflare account):
   ```
   cd Server
   npx wrangler login
   npx wrangler secret put STRAVA_CLIENT_ID
   npx wrangler secret put STRAVA_CLIENT_SECRET
   npx wrangler deploy
   ```
   It prints a URL like `https://repwave-strava.<you>.workers.dev`.
3. **Point the site at it**: in `web/config.js` set `stravaClientId` (public) and `stravaTokenUrl` to that URL, then push.
4. **Ask Strava to lift the athlete limit.** New apps connect only their owner (1 athlete). Submit the app for
   review from the Strava API settings page (developer program form) to allow other athletes. Until it's
   approved, other people can still use "Use your own Strava app" in the Log tab.

## Notes

- Only origins in `ALLOWED_ORIGINS` (wrangler.toml) can call the relay.
- Disconnect in the app revokes access on Strava and deletes the tokens from the device.
- Strava's API agreement forbids using Strava data for AI training; Repwave only uploads and reads nothing back.

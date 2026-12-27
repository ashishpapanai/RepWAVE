// Stateless Strava token relay for Repwave's shared Strava app (Cloudflare Worker).
// Strava's OAuth needs the app secret for code and refresh exchanges, and a secret can't ship in a
// public web page. This worker adds the secret and forwards the request. Nothing is stored or logged;
// workouts never pass through here (the browser uploads straight to Strava with the athlete's token).
//
// Secrets (wrangler secret put): STRAVA_CLIENT_ID, STRAVA_CLIENT_SECRET
// Var: ALLOWED_ORIGINS, comma separated, e.g. "https://ashishpapanai.github.io,http://localhost:8765"
export default {
  async fetch(request, env) {
    const origin = request.headers.get('Origin') || ''
    const allowed = (env.ALLOWED_ORIGINS || '').split(',').map(s => s.trim()).filter(Boolean)
    const cors = allowed.includes(origin)
      ? {'Access-Control-Allow-Origin': origin, 'Access-Control-Allow-Methods': 'POST', 'Access-Control-Allow-Headers': 'Content-Type', 'Access-Control-Max-Age': '86400', Vary: 'Origin'}
      : null
    if (!cors) return new Response('Origin not allowed', {status: 403})
    if (request.method === 'OPTIONS') return new Response(null, {status: 204, headers: cors})
    if (request.method !== 'POST') return new Response('POST only', {status: 405, headers: cors})

    let grant
    try { grant = await request.json() } catch { return Response.json({message: 'Bad JSON'}, {status: 400, headers: cors}) }
    const body = new URLSearchParams({client_id: env.STRAVA_CLIENT_ID, client_secret: env.STRAVA_CLIENT_SECRET})
    if (grant?.grant_type === 'authorization_code' && typeof grant.code === 'string') body.set('code', grant.code)
    else if (grant?.grant_type === 'refresh_token' && typeof grant.refresh_token === 'string') body.set('refresh_token', grant.refresh_token)
    else return Response.json({message: 'Unsupported grant'}, {status: 400, headers: cors})
    body.set('grant_type', grant.grant_type)

    const res = await fetch('https://www.strava.com/oauth/token', {method: 'POST', body})
    return new Response(res.body, {status: res.status, headers: {...cors, 'Content-Type': 'application/json', 'Cache-Control': 'no-store'}})
  },
}

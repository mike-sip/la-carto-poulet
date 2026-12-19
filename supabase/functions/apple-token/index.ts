// Sign in with Apple tokens, for App Review 5.1.1(v): deleting an account must revoke them.
// POST {"code"}: swaps the authorization code from the app for a refresh token and keeps it.
// DELETE: revokes the kept token and forgets it; the app calls it just before `delete_my_account`.
// Secrets (`supabase secrets set`): APPLE_TEAM_ID, APPLE_KEY_ID, APPLE_PRIVATE_KEY (the .p8 file's text).
// No imports: plain fetch and Web Crypto keep it dependency-free.

const env = (name: string) => Deno.env.get(name) ?? "";
const SUPABASE_URL = env("SUPABASE_URL");
const SERVICE_KEY = env("SUPABASE_SERVICE_ROLE_KEY");
const CLIENT_ID = env("APPLE_CLIENT_ID") || "fr.lacartopoulet.app";

const b64url = (bytes: Uint8Array) =>
  btoa(String.fromCharCode(...bytes)).replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_");
const text = (s: string) => new TextEncoder().encode(s);

/** Apple's client secret: a short-lived ES256 JWT signed with the Sign in with Apple key. */
async function clientSecret(): Promise<string> {
  const der = Uint8Array.from(atob(env("APPLE_PRIVATE_KEY").replace(/-----[^-]+-----|\s/g, "")), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const now = Math.floor(Date.now() / 1000);
  const header = b64url(text(JSON.stringify({ alg: "ES256", kid: env("APPLE_KEY_ID") })));
  const claims = b64url(text(JSON.stringify({
    iss: env("APPLE_TEAM_ID"), iat: now, exp: now + 300, aud: "https://appleid.apple.com", sub: CLIENT_ID,
  })));
  // Web Crypto signs ECDSA as raw r||s, the format JWT wants.
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, text(`${header}.${claims}`));
  return `${header}.${claims}.${b64url(new Uint8Array(signature))}`;
}

async function apple(path: "token" | "revoke", params: Record<string, string>): Promise<Response> {
  const body = new URLSearchParams({ ...params, client_id: CLIENT_ID, client_secret: await clientSecret() });
  return await fetch(`https://appleid.apple.com/auth/${path}`, { method: "POST", body });
}

const service = { apikey: SERVICE_KEY, Authorization: `Bearer ${SERVICE_KEY}` };
const tokensURL = (userID: string) => `${SUPABASE_URL}/rest/v1/apple_tokens?user_id=eq.${userID}`;

Deno.serve(async (req) => {
  const user = await fetch(`${SUPABASE_URL}/auth/v1/user`, {
    headers: { apikey: SERVICE_KEY, Authorization: req.headers.get("Authorization") ?? "" },
  });
  if (!user.ok) return new Response("unauthorized", { status: 401 });
  const userID: string = (await user.json()).id;

  if (req.method === "POST") {
    const { code } = await req.json().catch(() => ({}));
    if (typeof code !== "string" || !code) return new Response("missing code", { status: 400 });
    const exchange = await apple("token", { grant_type: "authorization_code", code });
    if (!exchange.ok) return new Response(`apple token: ${exchange.status}`, { status: 502 });
    const { refresh_token } = await exchange.json();
    // Apple sends a refresh token only the first time a code is swapped; keep the one we have otherwise.
    if (!refresh_token) return new Response(null, { status: 204 });
    const saved = await fetch(`${SUPABASE_URL}/rest/v1/apple_tokens`, {
      method: "POST",
      headers: { ...service, "Content-Type": "application/json", Prefer: "resolution=merge-duplicates" },
      body: JSON.stringify({ user_id: userID, refresh_token }),
    });
    return new Response(null, { status: saved.ok ? 204 : 500 });
  }

  if (req.method === "DELETE") {
    const rows = await fetch(tokensURL(userID), { headers: service });
    if (!rows.ok) return new Response("read failed", { status: 500 });
    const [row] = await rows.json();
    if (row) {
      const revoked = await apple("revoke", { token: row.refresh_token, token_type_hint: "refresh_token" });
      if (!revoked.ok) return new Response(`apple revoke: ${revoked.status}`, { status: 502 });
      await fetch(tokensURL(userID), { method: "DELETE", headers: service });
    }
    return new Response(null, { status: 204 });
  }

  return new Response("method not allowed", { status: 405 });
});

// Twimali Enterprise: the "paystack" Supabase Edge Function (round 30: records the card's country).
// Paste this whole file into Supabase > Edge Functions > paystack, and turn OFF "Verify JWT"
// (the function checks the sign-in itself, and Paystack's webhook has no sign-in).
// The secret key is NEVER in this file. You add it as a secret named PAYSTACK_SECRET_KEY.
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const SECRET = Deno.env.get('PAYSTACK_SECRET_KEY') || '';
const SB_URL = Deno.env.get('SUPABASE_URL') || '';
const SB_ANON = Deno.env.get('SUPABASE_ANON_KEY') || '';
const SB_SERVICE = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '';
const APP_URL = Deno.env.get('ENTERPRISE_URL') || 'https://enterprise.twimali.com/';
const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (o: unknown, s = 200) => new Response(JSON.stringify(o), { status: s, headers: { ...CORS, 'Content-Type': 'application/json' } });
const admin = createClient(SB_URL, SB_SERVICE, { auth: { persistSession: false } });
const isTest = SECRET.startsWith('sk_test_');

async function hmac512(key: string, body: string) {
  const k = await crypto.subtle.importKey('raw', new TextEncoder().encode(key), { name: 'HMAC', hash: 'SHA-512' }, false, ['sign']);
  const sig = await crypto.subtle.sign('HMAC', k, new TextEncoder().encode(body));
  return Array.from(new Uint8Array(sig)).map((b) => b.toString(16).padStart(2, '0')).join('');
}
async function ps(path: string, init?: RequestInit) {
  const r = await fetch('https://api.paystack.co' + path, { ...init, headers: { Authorization: 'Bearer ' + SECRET, 'Content-Type': 'application/json' } });
  return await r.json();
}
// Ask Paystack (not the browser) whether this reference was paid, then count it once.
async function settle(reference: string) {
  const v = await ps('/transaction/verify/' + encodeURIComponent(reference));
  const d = v && v.data;
  if (!v.status || !d) return { status: 'failed', message: 'Paystack did not know that payment.' };
  if (d.status !== 'success') {
    if (['ongoing', 'pending', 'processing', 'queued'].includes(d.status)) return { status: 'pending' };
    return { status: d.status === 'abandoned' ? 'abandoned' : 'failed' };
  }
  // The card's country (when it was a card) is only written down. It never decides the price: the price
  // and the currency were fixed in the database when the payment was started.
  const cardCountry = d.authorization && d.authorization.country_code ? String(d.authorization.country_code).toUpperCase().slice(0, 3) : null;
  const f = await admin.rpc('ps_finish', { p_ref: reference, p_amount: Number(d.amount) / 100, p_currency: d.currency, p_card_country: cardCountry });
  if (f.error) return { status: 'failed', message: f.error.message };
  return f.data;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json({ error: 'POST only.' }, 405);
  if (!SECRET) return json({ error: 'Payments are not switched on yet.' }, 503);
  const raw = await req.text();

  // 1. Paystack's webhook: proven by its signature, no sign-in.
  const sig = req.headers.get('x-paystack-signature');
  if (sig) {
    if (sig !== await hmac512(SECRET, raw)) return json({ error: 'Bad signature.' }, 401);
    try {
      const ev = JSON.parse(raw);
      if (ev.event === 'charge.success' && ev.data && String(ev.data.reference || '').startsWith('ENT-')) await settle(ev.data.reference);
    } catch (_e) { /* ignore */ }
    return json({ ok: true });
  }

  // 2. From the app: needs a signed-in person.
  let body: any = {};
  try { body = JSON.parse(raw || '{}'); } catch (_e) { return json({ error: 'Bad request.' }, 400); }
  const jwt = (req.headers.get('authorization') || '').replace(/^Bearer\s+/i, '');
  const who = await createClient(SB_URL, SB_ANON, { auth: { persistSession: false } }).auth.getUser(jwt);
  const user = who.data && who.data.user;
  if (!user) return json({ error: 'Please sign in again.' }, 401);

  if (body.action === 'config') return json({ on: true, test: isTest });

  if (body.action === 'start') {
    const kind = ['fee', 'month', 'quarter', 'year'].includes(body.kind) ? body.kind : 'month';
    const reference = 'ENT-' + crypto.randomUUID().replace(/-/g, '').slice(0, 16).toUpperCase();
    const s = await admin.rpc('ps_start', { p_user: user.id, p_kind: kind, p_company: kind === 'fee' ? body.company : null, p_ref: reference });
    if (s.error) return json({ error: s.error.message }, 400);
    const t = await ps('/transaction/initialize', { method: 'POST', body: JSON.stringify({
      email: user.email, amount: Math.round(Number(s.data.amount) * 100), currency: s.data.currency, reference,
      callback_url: APP_URL, metadata: { app: 'twimali-enterprise', kind, user_id: user.id, company_id: body.company || null },
    }) });
    if (!t.status || !t.data) return json({ error: 'Paystack would not start the payment. Please try again.' }, 502);
    return json({ url: t.data.authorization_url, reference });
  }

  if (body.action === 'verify') {
    const reference = String(body.reference || '');
    if (!reference.startsWith('ENT-')) return json({ error: 'Bad request.' }, 400);
    const o = await admin.rpc('ps_owner', { p_ref: reference });
    if (o.error || o.data !== user.id) return json({ error: 'That payment is not yours.' }, 403);
    return json(await settle(reference));
  }
  return json({ error: 'Bad request.' }, 400);
});

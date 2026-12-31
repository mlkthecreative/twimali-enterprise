// Twimali Enterprise: the "push" Supabase Edge Function (alerts on the phone, round 32).
// Paste this whole file into Supabase > Edge Functions > Deploy a new function > Via Editor, name it  push
// and turn OFF "Verify JWT" (the function checks who is calling itself).
//
// It does two jobs:
//   1. Every morning a scheduled task calls it with your secret word (header x-cron-secret). It asks the database what is
//      due, sends each alert once, and writes down that it was sent.
//   2. The "Send a test alert" button in Plan and billing calls it with the signed-in person's sign-in. It sends one test
//      alert to that person's own devices only.
//
// The PRIVATE alert key and the secret word are NEVER in this file. You add them as secrets:
//   VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY, VAPID_SUBJECT (for example mailto:twimali.by.mk@gmail.com), CRON_SECRET.
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import webpush from 'npm:web-push@3.6.7';

const SB_URL = Deno.env.get('SUPABASE_URL') || '';
const SB_ANON = Deno.env.get('SUPABASE_ANON_KEY') || '';
const SB_SERVICE = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '';
const PUB = Deno.env.get('VAPID_PUBLIC_KEY') || '';
const PRIV = Deno.env.get('VAPID_PRIVATE_KEY') || '';
const SUBJECT = Deno.env.get('VAPID_SUBJECT') || 'mailto:twimali.by.mk@gmail.com';
const CRON = Deno.env.get('CRON_SECRET') || '';
const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info, x-cron-secret',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (o: unknown, s = 200) => new Response(JSON.stringify(o), { status: s, headers: { ...CORS, 'Content-Type': 'application/json' } });
const admin = createClient(SB_URL, SB_SERVICE, { auth: { persistSession: false } });

type Sub = { endpoint: string; p256dh: string; auth: string };

// Sends one alert to every device in subs. Returns how many devices took it. A device that is gone (404 or 410) is removed.
async function sendTo(subs: Sub[], payload: Record<string, string>) {
  let ok = 0;
  for (const s of subs) {
    try {
      await webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, JSON.stringify(payload), { TTL: 60 * 60 * 24 });
      ok++;
    } catch (e) {
      const code = (e as { statusCode?: number }).statusCode;
      if (code === 404 || code === 410) await admin.rpc('push_gone', { p_endpoint: s.endpoint });
    }
  }
  return ok;
}

// A constant-time comparison, so the secret word cannot be guessed by timing.
function same(a: string, b: string) {
  if (!a || !b || a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json({ error: 'Use POST.' }, 405);
  if (!PUB || !PRIV) return json({ error: 'The alert keys are not set up yet.' }, 503);
  webpush.setVapidDetails(SUBJECT, PUB, PRIV);

  // Job 1: the morning run
  const secret = req.headers.get('x-cron-secret') || '';
  if (secret) {
    if (!same(secret, CRON)) return json({ error: 'Not allowed.' }, 401);
    const { data, error } = await admin.rpc('push_due');
    if (error) return json({ error: 'Could not read what is due.' }, 500);
    let sent = 0, items = 0;
    for (const it of (data || []) as Array<{ user_id: string; key: string; title: string; body: string; url: string; subs: Sub[] }>) {
      items++;
      const n = await sendTo(it.subs || [], { title: it.title, body: it.body, url: it.url, tag: it.key });
      if (n > 0) { sent += n; await admin.rpc('push_done', { p_user: it.user_id, p_key: it.key }); }
    }
    return json({ items, sent });
  }

  // Job 2: a test alert to the signed-in person's own devices
  const auth = req.headers.get('Authorization') || '';
  if (!auth.startsWith('Bearer ')) return json({ error: 'Please sign in first.' }, 401);
  const asUser = createClient(SB_URL, SB_ANON, { global: { headers: { Authorization: auth } }, auth: { persistSession: false } });
  const { data: u } = await asUser.auth.getUser();
  if (!u || !u.user) return json({ error: 'Please sign in first.' }, 401);
  const { data: subs } = await admin.rpc('push_subs_of', { p_user: u.user.id });
  const list = (subs || []) as Sub[];
  if (!list.length) return json({ error: 'This device has not turned alerts on yet.' }, 400);
  const n = await sendTo(list, { title: 'Twimali Enterprise', body: 'This is a test alert. Alerts are working on this device.', url: 'home', tag: 'test' });
  return n > 0 ? json({ sent: n }) : json({ error: 'The alert could not be delivered. Turn alerts off and on again.' }, 502);
});

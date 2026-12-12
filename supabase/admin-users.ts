// Supabase Edge Function „admin-users“
// Nur der Admin (Brian) darf hiermit Konten anlegen oder Passwörter neu setzen.
// Der geheime Service-Schlüssel bleibt auf dem Server und landet nie in der App.
import { createClient } from 'npm:@supabase/supabase-js@2';

const DOMAIN = 'liftlog.app';
const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } });

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'Nur POST' }, 405);
  try {
    const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    // 1) Wer ruft an? Muss eingeloggt UND Admin sein.
    const token = (req.headers.get('Authorization') || '').replace(/^Bearer\s+/i, '');
    const { data: { user }, error: authErr } = await admin.auth.getUser(token);
    if (authErr || !user) return json({ error: 'Nicht eingeloggt' }, 401);
    const { data: me } = await admin.from('profiles').select('is_admin').eq('id', user.id).maybeSingle();
    if (!me?.is_admin) return json({ error: 'Nur der Admin darf das' }, 403);

    const body = await req.json().catch(() => ({}));
    const password = String(body.password || '');
    if (password.length < 8) return json({ error: 'Passwort braucht mindestens 8 Zeichen' }, 400);

    // 2) Neues Konto anlegen
    if (body.action === 'create') {
      const name = String(body.username || '').trim();
      if (!/^[A-Za-z0-9._-]{2,30}$/.test(name)) {
        return json({ error: 'Benutzername: 2–30 Zeichen, nur Buchstaben (ohne Umlaute), Zahlen, Punkt, Strich' }, 400);
      }
      const { data, error } = await admin.auth.admin.createUser({
        email: name.toLowerCase() + '@' + DOMAIN, password, email_confirm: true,
      });
      if (error) return json({ error: /already|exists|registered/i.test(error.message) ? 'Benutzername ist schon vergeben' : error.message }, 400);
      const display = name.charAt(0).toUpperCase() + name.slice(1);
      const { error: pErr } = await admin.from('profiles').insert({ id: data.user.id, name: display, is_admin: false });
      if (pErr) return json({ error: 'Konto erstellt, Profil fehlgeschlagen: ' + pErr.message }, 500);
      return json({ ok: true, id: data.user.id, name: display });
    }

    // 3) Passwort für ein Konto neu setzen
    if (body.action === 'password') {
      const id = String(body.user_id || '');
      const { error } = await admin.auth.admin.updateUserById(id, { password });
      if (error) return json({ error: error.message }, 400);
      return json({ ok: true });
    }

    return json({ error: 'Unbekannte Aktion' }, 400);
  } catch (e) {
    return json({ error: String((e as Error)?.message || e) }, 500);
  }
});

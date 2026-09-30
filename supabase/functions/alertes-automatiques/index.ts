/**
 * Edge Function : alertes-automatiques
 *
 * Vérifie les seuils d'alerte pour tous les établissements et envoie
 * un email Resend aux managers concernés.
 *
 * Déclenchement recommandé : pg_cron ou appel HTTP quotidien (ex. fin de journée)
 *
 * Prérequis :
 *   supabase secrets set RESEND_API_KEY=re_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxx
 *   supabase functions deploy alertes-automatiques
 */

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { serve } from 'https://deno.land/std@0.224.0/http/server.ts';

const RESEND_API_KEY = Deno.env.get('RESEND_API_KEY') ?? '';
const SUPABASE_URL   = Deno.env.get('SUPABASE_URL')   ?? '';
const SUPABASE_SVC   = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
const EMAIL_DEST     = 'capitalesupermarche@gmail.com';
const EMAIL_FROM     = 'BIK Resto Alertes <alertes@notifications.bik-resto.com>';

serve(async () => {
  const supabase = createClient(SUPABASE_URL, SUPABASE_SVC, {
    auth: { persistSession: false }
  });

  // Récupérer tous les restaurants ayant des seuils configurés
  const { data: seuils, error: err } = await supabase
    .from('seuils_alertes')
    .select('restaurant_id, seuil_achats_mensuel, alerte_solde_negatif');

  if (err) {
    return new Response(JSON.stringify({ error: err.message }), { status: 500 });
  }

  const envois: string[] = [];

  for (const s of seuils ?? []) {
    if (!s.alerte_solde_negatif && s.seuil_achats_mensuel === 0) continue;

    const { data: alertes } = await supabase.rpc(
      'verifier_alertes_restaurant',
      { p_restaurant_id: s.restaurant_id }
    );

    if (!alertes || alertes.length === 0) continue;

    // Nom du restaurant
    const { data: resto } = await supabase
      .from('restaurants')
      .select('nom')
      .eq('id', s.restaurant_id)
      .single();

    const nomResto = resto?.nom ?? s.restaurant_id;
    const messages = (alertes as any[]).map((a: any) => `• ${a.message}`).join('\n');
    const html = genererHtmlAlerte(nomResto, alertes as any[]);

    const res = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${RESEND_API_KEY}`,
      },
      body: JSON.stringify({
        from:    EMAIL_FROM,
        to:      [EMAIL_DEST],
        subject: `🚨 Alerte BIK Resto — ${nomResto}`,
        html,
        text: `BIK Resto — Alertes automatiques\n${nomResto}\n\n${messages}`,
      }),
    });

    if (res.ok) envois.push(nomResto);
  }

  return new Response(
    JSON.stringify({ ok: true, envois }),
    { status: 200, headers: { 'Content-Type': 'application/json' } }
  );
});

function genererHtmlAlerte(nomResto: string, alertes: any[]): string {
  const dateStr = new Intl.DateTimeFormat('fr-FR', {
    day: '2-digit', month: '2-digit', year: 'numeric',
    hour: '2-digit', minute: '2-digit'
  }).format(new Date());

  const lignes = alertes.map(a => `
    <tr style="border-bottom:1px solid #e2e8f0">
      <td style="padding:8px;color:#dc2626">${icone(a.type)}</td>
      <td style="padding:8px">${a.message}</td>
    </tr>`).join('');

  return `
<!DOCTYPE html><html lang="fr">
<head><meta charset="utf-8"></head>
<body style="font-family:Arial,sans-serif;color:#1e293b;max-width:600px;margin:0 auto;padding:24px">
  <h1 style="font-size:20px;color:#dc2626">🚨 Alertes BIK Resto</h1>
  <p style="color:#64748b;margin-top:0">${nomResto} &middot; ${dateStr}</p>
  <hr style="border:none;border-top:1px solid #e2e8f0;margin:16px 0">
  <table style="width:100%;border-collapse:collapse;font-size:14px">${lignes}</table>
  <hr style="border:none;border-top:1px solid #e2e8f0;margin:24px 0 12px">
  <p style="font-size:11px;color:#94a3b8">Alerte automatique générée par BIK Resto</p>
</body></html>`;
}

function icone(type: string): string {
  if (type === 'solde_negatif') return '📉';
  if (type === 'seuil_achats') return '🛒';
  return '⚠️';
}

/**
 * Edge Function : envoyer-rapport-mensuel
 *
 * Appelle rapport_mensuel() en tant que service_role, formate un email HTML
 * lisible par un comptable, et l'envoie via l'API Resend.
 *
 * Prérequis :
 *   1. Créer un compte sur https://resend.com (gratuit : 3 000 mails/mois)
 *   2. Vérifier un domaine ou utiliser l'adresse par défaut Resend
 *   3. Ajouter le secret dans le dashboard Supabase :
 *        supabase secrets set RESEND_API_KEY=re_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxx
 *   4. Déployer :
 *        supabase functions deploy envoyer-rapport-mensuel
 */

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { serve } from 'https://deno.land/std@0.224.0/http/server.ts';

const RESEND_API_KEY  = Deno.env.get('RESEND_API_KEY') ?? '';
const SUPABASE_URL    = Deno.env.get('SUPABASE_URL')    ?? '';
const SUPABASE_SVC    = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
const EMAIL_DEST      = 'capitalesupermarche@gmail.com';
const EMAIL_FROM      = 'BIK Resto <rapport@notifications.bik-resto.com>';

serve(async (req) => {
  try {
    const { annee, mois, restaurant_id } = await req.json();

    if (!annee || !mois) {
      return new Response(
        JSON.stringify({ error: 'Paramètres annee et mois requis' }),
        { status: 400, headers: { 'Content-Type': 'application/json' } }
      );
    }

    // Appel RPC avec service_role pour contourner RLS côté edge function
    const supabase = createClient(SUPABASE_URL, SUPABASE_SVC, {
      auth: { persistSession: false }
    });

    const { data: rapport, error: rpcErr } = await supabase.rpc(
      'rapport_mensuel',
      { p_annee: annee, p_mois: mois, p_restaurant_id: restaurant_id ?? null }
    );

    if (rpcErr) throw rpcErr;

    const html = genererHtml(rapport);
    const nomMois = new Intl.DateTimeFormat('fr-FR', {
      month: 'long', year: 'numeric'
    }).format(new Date(annee, mois - 1));

    const res = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${RESEND_API_KEY}`,
      },
      body: JSON.stringify({
        from:    EMAIL_FROM,
        to:      [EMAIL_DEST],
        subject: `Rapport mensuel ${rapport.restaurant_nom} — ${nomMois}`,
        html,
      }),
    });

    if (!res.ok) {
      const errBody = await res.text();
      throw new Error(`Resend error ${res.status}: ${errBody}`);
    }

    return new Response(
      JSON.stringify({ ok: true, message: `Email envoyé à ${EMAIL_DEST}` }),
      { status: 200, headers: { 'Content-Type': 'application/json' } }
    );
  } catch (e) {
    return new Response(
      JSON.stringify({ error: String(e) }),
      { status: 500, headers: { 'Content-Type': 'application/json' } }
    );
  }
});

// ── Formatage FCFA ────────────────────────────────────────────────────────────

function fcfa(montant: number): string {
  return new Intl.NumberFormat('fr-FR').format(montant) + ' FCFA';
}

// ── Génération HTML email ─────────────────────────────────────────────────────

function genererHtml(r: any): string {
  const nomMois = new Intl.DateTimeFormat('fr-FR', {
    month: 'long', year: 'numeric'
  }).format(new Date(r.annee, r.mois - 1));

  const couleurBenefice = r.benefice_net >= 0 ? '#16a34a' : '#dc2626';
  const couleurSolde    = r.solde        >= 0 ? '#16a34a' : '#dc2626';
  const dateGen = new Intl.DateTimeFormat('fr-FR', {
    day: '2-digit', month: '2-digit', year: 'numeric',
    hour: '2-digit', minute: '2-digit'
  }).format(new Date());

  const lignesAchats = (r.achats_par_categorie || [])
    .map((a: any) => `<tr>
      <td style="padding:4px 8px">${a.emoji} ${a.nom}</td>
      <td style="padding:4px 8px;text-align:right">${fcfa(a.montant)}</td>
    </tr>`)
    .join('');

  const lignesCharges = (r.charges_detail || [])
    .map((c: any) => `<tr>
      <td style="padding:4px 8px">${c.libelle}</td>
      <td style="padding:4px 8px;text-align:right">${fcfa(c.montant)}</td>
    </tr>`)
    .join('');

  return `
<!DOCTYPE html>
<html lang="fr">
<head><meta charset="utf-8"></head>
<body style="font-family:Arial,sans-serif;color:#1e293b;max-width:600px;margin:0 auto;padding:24px">

  <h1 style="font-size:22px;margin-bottom:4px">BIK Resto — Rapport mensuel</h1>
  <p style="color:#64748b;margin-top:0">${r.restaurant_nom} &middot; ${nomMois}</p>
  <hr style="border:none;border-top:1px solid #e2e8f0;margin:16px 0">

  <!-- CA -->
  <h2 style="font-size:16px;color:#0f172a">📊 Chiffre d'affaires</h2>
  <table style="width:100%;border-collapse:collapse;font-size:14px">
    <tr style="background:#f8fafc">
      <td style="padding:6px 8px;font-weight:bold">CA total</td>
      <td style="padding:6px 8px;text-align:right;font-weight:bold;font-size:18px">${fcfa(r.ca)}</td>
    </tr>
    <tr>
      <td style="padding:4px 8px;color:#64748b">Nb. commandes</td>
      <td style="padding:4px 8px;text-align:right">${r.nb_commandes}</td>
    </tr>
  </table>

  <!-- Achats -->
  <h2 style="font-size:16px;color:#0f172a;margin-top:20px">🛒 Achats fournisseurs</h2>
  <table style="width:100%;border-collapse:collapse;font-size:14px">
    ${lignesAchats || '<tr><td colspan="2" style="padding:4px 8px;color:#64748b">(aucun achat)</td></tr>'}
    <tr style="background:#f8fafc;font-weight:bold">
      <td style="padding:6px 8px">Total achats</td>
      <td style="padding:6px 8px;text-align:right">${fcfa(r.achats_total)}</td>
    </tr>
  </table>

  <!-- Charges -->
  <h2 style="font-size:16px;color:#0f172a;margin-top:20px">📋 Charges fixes</h2>
  <table style="width:100%;border-collapse:collapse;font-size:14px">
    ${lignesCharges || '<tr><td colspan="2" style="padding:4px 8px;color:#64748b">(aucune charge)</td></tr>'}
    <tr style="background:#f8fafc;font-weight:bold">
      <td style="padding:6px 8px">Total charges</td>
      <td style="padding:6px 8px;text-align:right">${fcfa(r.charges_fixes)}</td>
    </tr>
  </table>

  <!-- Résultat -->
  <h2 style="font-size:16px;color:#0f172a;margin-top:20px">⚖️ Résultat</h2>
  <table style="width:100%;border-collapse:collapse;font-size:14px">
    <tr>
      <td style="padding:6px 8px">Solde (CA − Achats)</td>
      <td style="padding:6px 8px;text-align:right;color:${couleurSolde};font-weight:bold">${fcfa(r.solde)}</td>
    </tr>
    <tr style="background:#f8fafc">
      <td style="padding:8px;font-weight:bold;font-size:15px">Bénéfice net (après charges)</td>
      <td style="padding:8px;text-align:right;font-weight:bold;font-size:18px;color:${couleurBenefice}">${fcfa(r.benefice_net)}</td>
    </tr>
  </table>

  <hr style="border:none;border-top:1px solid #e2e8f0;margin:24px 0 12px">
  <p style="font-size:11px;color:#94a3b8">
    Généré automatiquement le ${dateGen} par BIK Resto
  </p>
</body>
</html>`;
}

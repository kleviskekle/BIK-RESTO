-- 085 - Suivi des remises de caisse par serveuse (écran manager « Ce soir »)
-- Pour chaque serveuse / brochettier : l'argent encaissé sur la journée de
-- service (6 h -> 6 h, heure de Lomé), ce que le manager a déjà validé, ce qui
-- est en attente, refusé ou jamais envoyé à la caisse, et le reste à remettre.
-- Les ventes encaissées par un manager ou un admin sont à part : il a déjà
-- l'argent, il n'y a pas de remise à faire.
-- Ajoute aussi recevoir_fonds_commande : le manager marque comme reçu l'argent
-- d'une commande, même si la serveuse ne l'a jamais envoyée à la caisse.
-- Prérequis : 061 et 063. Relançable. Aucun UPDATE/DELETE sans WHERE
-- (safeupdate est chargé pour les appels PostgREST).

begin;

-- ── 1. Commandes encaissées par un agent qui doit remettre l'argent ─────────

create or replace function public.remises_commandes_agents(
  p_restaurant uuid, p_debut timestamptz, p_fin timestamptz)
returns table (
  commande_id  uuid,
  numero       int,
  agent_id     uuid,
  agent_nom    text,
  agent_role   text,
  total_cfa    bigint,
  mode_paiement text,
  encaisse_le  timestamptz,
  etat         text,          -- validee | en_attente | refusee | non_envoyee
  demande_le   timestamptz,
  traite_le    timestamptz
)
language sql stable security definer set search_path = public
as $fn$
  select c.id,
         c.numero,
         c.encaisse_par_id,
         coalesce(nullif(trim(concat_ws(' ', u.prenom, u.nom_famille)), ''), u.nom, 'Inconnu')::text,
         u.role::text,
         round(coalesce(c.total_cfa, 0))::bigint,
         c.mode_paiement::text,
         c.encaisse_le,
         case c.remise_caisse_statut
           when 'validee'    then 'validee'
           when 'en_attente' then 'en_attente'
           when 'refusee'    then 'refusee'
           else 'non_envoyee'
         end,
         r.created_at,
         r.validated_at
  from public.commandes c
  join public.utilisateurs u on u.id = c.encaisse_par_id
  left join public.remises_caisse r on r.commande_id = c.id
  where c.restaurant_id = p_restaurant
    and c.encaisse_le >= p_debut
    and c.encaisse_le <  p_fin
    and c.statut <> 'annulee'
    and u.role::text in ('serveuse', 'brochettier')
$fn$;

revoke execute on function public.remises_commandes_agents(uuid, timestamptz, timestamptz)
  from public, anon, authenticated;

-- ── 2. suivi_remises_caisse (manager / admin) ───────────────────────────────

create or replace function public.suivi_remises_caisse(p_jour date default null)
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v       public.utilisateurs%rowtype;
  v_jour  date := coalesce(p_jour, ((now() at time zone 'Africa/Lome') - interval '6 hours')::date);
  v_debut timestamptz := (v_jour + time '06:00') at time zone 'Africa/Lome';
  v_fin   timestamptz := v_debut + interval '1 day';
begin
  v := public.exiger_employe(array['manager', 'admin']);

  return jsonb_build_object(
    'jour',  v_jour,
    'debut', v_debut,
    'fin',   v_fin,

    -- Par serveuse : attendu, validé, en attente, refusé, jamais envoyé.
    'serveuses', coalesce((
      select jsonb_agg(s.x order by (s.x->>'a_remettre')::bigint desc, s.x->>'nom')
      from (
        select jsonb_build_object(
          'agent_id',        k.agent_id,
          'nom',             k.agent_nom,
          'role',            k.agent_role,
          'nb',              count(*),
          'total',           sum(k.total_cfa),
          'especes',         coalesce(sum(k.total_cfa) filter (where k.mode_paiement = 'espece'), 0),
          'validee',         coalesce(sum(k.total_cfa) filter (where k.etat = 'validee'), 0),
          'en_attente',      coalesce(sum(k.total_cfa) filter (where k.etat = 'en_attente'), 0),
          'nb_en_attente',   count(*) filter (where k.etat = 'en_attente'),
          'refusee',         coalesce(sum(k.total_cfa) filter (where k.etat = 'refusee'), 0),
          'nb_refusee',      count(*) filter (where k.etat = 'refusee'),
          'non_envoyee',     coalesce(sum(k.total_cfa) filter (where k.etat = 'non_envoyee'), 0),
          'nb_non_envoyee',  count(*) filter (where k.etat = 'non_envoyee'),
          'a_remettre',      coalesce(sum(k.total_cfa) filter (where k.etat <> 'validee'), 0),
          'commandes', coalesce(jsonb_agg(jsonb_build_object(
                         'commande_id',   k.commande_id,
                         'numero',        k.numero,
                         'agent_nom',     k.agent_nom,
                         'total',         k.total_cfa,
                         'mode_paiement', k.mode_paiement,
                         'encaisse_le',   k.encaisse_le,
                         'etat',          k.etat,
                         'demande_le',    k.demande_le)
                       order by k.encaisse_le) filter (where k.etat <> 'validee'), '[]'::jsonb)
        ) as x
        from public.remises_commandes_agents(v.restaurant_id, v_debut, v_fin) k
        group by k.agent_id, k.agent_nom, k.agent_role
      ) s), '[]'::jsonb),

    -- Ventes encaissées par un manager / admin : pas de remise à faire.
    'ventes_manager', (
      select jsonb_build_object(
        'nb',      count(*),
        'total',   round(coalesce(sum(c.total_cfa), 0))::bigint,
        'especes', round(coalesce(sum(c.total_cfa) filter (where c.mode_paiement = 'espece'), 0))::bigint)
      from public.commandes c
      join public.utilisateurs u on u.id = c.encaisse_par_id
      where c.restaurant_id = v.restaurant_id
        and c.encaisse_le >= v_debut
        and c.encaisse_le <  v_fin
        and c.statut <> 'annulee'
        and u.role::text in ('manager', 'admin')),

    -- Les 30 jours précédents : argent encaissé par une serveuse et jamais validé.
    'anciennes', coalesce((
      select jsonb_agg(jsonb_build_object(
               'commande_id',   k.commande_id,
               'numero',        k.numero,
               'agent_nom',     k.agent_nom,
               'total',         k.total_cfa,
               'mode_paiement', k.mode_paiement,
               'encaisse_le',   k.encaisse_le,
               'etat',          k.etat,
               'demande_le',    k.demande_le)
             order by k.encaisse_le)
      from public.remises_commandes_agents(v.restaurant_id, v_debut - interval '30 days', v_debut) k
      where k.etat <> 'validee'), '[]'::jsonb)
  );
end;
$fn$;

revoke execute on function public.suivi_remises_caisse(date) from public, anon;
grant  execute on function public.suivi_remises_caisse(date) to authenticated;

-- ── 3. recevoir_fonds_commande (manager / admin) ────────────────────────────
-- Valide la remise d'une commande encaissée par une serveuse, qu'elle soit en
-- attente, refusée ou jamais envoyée. Crée la ligne remises_caisse si besoin.

create or replace function public.recevoir_fonds_commande(p_commande_id uuid)
returns void
language plpgsql security definer set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  c public.commandes%rowtype;
  a public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  select * into c from public.commandes
  where id = p_commande_id and restaurant_id = v.restaurant_id
  for update;
  if not found then
    raise exception 'COMMANDE_INTROUVABLE';
  end if;
  if c.statut = 'annulee' or c.encaisse_le is null then
    raise exception 'COMMANDE_NON_ENCAISSEE';
  end if;
  if c.remise_caisse_statut = 'validee' then
    raise exception 'REMISE_DEJA_VALIDEE';
  end if;

  select * into a from public.utilisateurs where id = c.encaisse_par_id;
  if not found then
    raise exception 'ENCAISSEUR_INCONNU';
  end if;
  if a.role::text not in ('serveuse', 'brochettier') then
    raise exception 'ENCAISSEE_PAR_UN_MANAGER';
  end if;

  insert into public.remises_caisse
    (commande_id, restaurant_id, serveuse_id, serveuse_nom, montant, mode_paiement,
     statut, validated_at, manager_id)
  values
    (c.id, c.restaurant_id, a.id,
     coalesce(nullif(trim(concat_ws(' ', a.prenom, a.nom_famille)), ''), a.nom, 'Serveuse'),
     round(coalesce(c.total_cfa, 0))::int, c.mode_paiement, 'accepte', now(), v.id)
  on conflict (commande_id) do update
    set statut       = 'accepte',
        validated_at = now(),
        manager_id   = excluded.manager_id;

  update public.commandes
  set    remise_caisse_statut     = 'validee',
         remise_caisse_le         = coalesce(remise_caisse_le, now()),
         remise_caisse_manager_id = v.id
  where  id = c.id;
end;
$fn$;

revoke execute on function public.recevoir_fonds_commande(uuid) from public, anon;
grant  execute on function public.recevoir_fonds_commande(uuid) to authenticated;

commit;

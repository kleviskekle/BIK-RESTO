-- 027 - Gamification : objectifs d'equipe, challenge de ventes, primes
-- Prerequis : migrations 001 a 026. Relancable. Tout ou rien (transaction).
--
--   * parametres_gamification (1 ligne par etablissement, creee avec des valeurs
--     par defaut) : objectif CA du jour / de la semaine, prime d'equipe du jour,
--     activites "challenge" (ventes additionnelles : desserts, boissons...),
--     montants des primes suggerees.
--   * progression_objectifs() (tous) : CA du jour / de la semaine (commandes
--     non annulees) face aux objectifs.
--   * challenge_equipe(periode) (tous) : 'semaine' ou 'mois' ; par vendeur :
--     commandes, CA, ventes additionnelles (quantite et CA des articles des
--     activites challenge) ; classe par ventes additionnelles.
--   * primes_du_mois(mois) (manager, admin) : suggestions (podium + meilleur
--     vendeur de chaque activite challenge) et primes deja validees.
--   * valider_primes(mois, primes) (manager, admin) : enregistre les primes
--     ajustees du mois (remplace la validation precedente du meme mois).
--   * definir_parametres_gamification(...) (manager, admin).

begin;

create table if not exists public.parametres_gamification (
  restaurant_id uuid primary key references public.restaurants (id) on delete cascade,
  objectif_jour bigint not null default 250000,
  objectif_semaine bigint not null default 1500000,
  prime_equipe_jour bigint not null default 0,
  activites_challenge uuid[] not null default '{}',
  prime_or bigint not null default 2500,
  prime_argent bigint not null default 1500,
  prime_bronze bigint not null default 1000,
  prime_categorie bigint not null default 2500,
  modifie_le timestamptz not null default now()
);
alter table public.parametres_gamification enable row level security;

create table if not exists public.primes (
  id uuid primary key default gen_random_uuid(),
  restaurant_id uuid not null references public.restaurants (id) on delete cascade,
  mois text not null,
  utilisateur_id uuid not null references public.utilisateurs (id) on delete cascade,
  montant bigint not null check (montant >= 0),
  motif text not null,
  valide_par_id uuid references public.utilisateurs (id),
  valide_le timestamptz not null default now()
);
create index if not exists primes_restaurant_mois on public.primes (restaurant_id, mois);
alter table public.primes enable row level security;

-- Parametres de l'etablissement (crees a la premiere lecture, challenge par
-- defaut : glaces / desserts / bar / boissons / cocktails).
create or replace function public.parametres_jeu(p_restaurant uuid)
returns public.parametres_gamification
language plpgsql
security definer
set search_path = public
as $fn$
declare
  p public.parametres_gamification%rowtype;
begin
  select * into p from public.parametres_gamification where restaurant_id = p_restaurant;
  if not found then
    insert into public.parametres_gamification (restaurant_id, activites_challenge)
    values (
      p_restaurant,
      coalesce((
        select array_agg(a.id) from public.me_activites a
        where a.restaurant_id = p_restaurant
        and (a.nom ilike '%glac%' or a.nom ilike '%dessert%' or a.nom ilike '%bar%'
             or a.nom ilike '%boisson%' or a.nom ilike '%cocktail%')
      ), '{}')
    )
    on conflict (restaurant_id) do nothing;
    select * into p from public.parametres_gamification where restaurant_id = p_restaurant;
  end if;
  return p;
end;
$fn$;

create or replace function public.lire_parametres_gamification()
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  p public.parametres_gamification%rowtype;
begin
  v := public.exiger_employe(array['serveuse', 'cuisinier', 'brochettier', 'manager', 'admin']);
  p := public.parametres_jeu(v.restaurant_id);
  return jsonb_build_object(
    'objectif_jour', p.objectif_jour,
    'objectif_semaine', p.objectif_semaine,
    'prime_equipe_jour', p.prime_equipe_jour,
    'prime_or', p.prime_or,
    'prime_argent', p.prime_argent,
    'prime_bronze', p.prime_bronze,
    'prime_categorie', p.prime_categorie,
    'activites_challenge', coalesce((
      select jsonb_agg(jsonb_build_object('id', a.id, 'nom', a.nom) order by a.nom)
      from public.me_activites a where a.id = any (p.activites_challenge)
    ), '[]'::jsonb)
  );
end;
$fn$;

create or replace function public.definir_parametres_gamification(
  p_objectif_jour bigint,
  p_objectif_semaine bigint,
  p_prime_equipe_jour bigint,
  p_activites uuid[],
  p_prime_or bigint,
  p_prime_argent bigint,
  p_prime_bronze bigint,
  p_prime_categorie bigint
)
returns void
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  if coalesce(p_objectif_jour, -1) < 0 or coalesce(p_objectif_semaine, -1) < 0
     or coalesce(p_prime_equipe_jour, -1) < 0 or coalesce(p_prime_or, -1) < 0
     or coalesce(p_prime_argent, -1) < 0 or coalesce(p_prime_bronze, -1) < 0
     or coalesce(p_prime_categorie, -1) < 0 then
    raise exception 'MONTANT_INVALIDE';
  end if;
  perform public.parametres_jeu(v.restaurant_id);
  update public.parametres_gamification
  set objectif_jour = p_objectif_jour,
      objectif_semaine = p_objectif_semaine,
      prime_equipe_jour = p_prime_equipe_jour,
      activites_challenge = coalesce((
        select array_agg(a.id) from public.me_activites a
        where a.id = any (coalesce(p_activites, '{}')) and a.restaurant_id = v.restaurant_id
      ), '{}'),
      prime_or = p_prime_or,
      prime_argent = p_prime_argent,
      prime_bronze = p_prime_bronze,
      prime_categorie = p_prime_categorie,
      modifie_le = now()
  where restaurant_id = v.restaurant_id;
end;
$fn$;

create or replace function public.progression_objectifs()
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  p public.parametres_gamification%rowtype;
begin
  v := public.exiger_employe(array['serveuse', 'cuisinier', 'brochettier', 'manager', 'admin']);
  p := public.parametres_jeu(v.restaurant_id);
  return jsonb_build_object(
    'objectif_jour', p.objectif_jour,
    'objectif_semaine', p.objectif_semaine,
    'prime_equipe_jour', p.prime_equipe_jour,
    'ca_jour', (
      select round(coalesce(sum(c.total_cfa), 0))::bigint from public.commandes c
      where c.restaurant_id = v.restaurant_id and c.statut <> 'annulee'
      and c.created_at >= date_trunc('day', now())
    ),
    'ca_semaine', (
      select round(coalesce(sum(c.total_cfa), 0))::bigint from public.commandes c
      where c.restaurant_id = v.restaurant_id and c.statut <> 'annulee'
      and c.created_at >= date_trunc('week', now())
    )
  );
end;
$fn$;

-- Performances des vendeurs sur une periode (base du classement et des primes).
create or replace function public.performances_vendeurs(p_restaurant uuid, p_debut timestamptz, p_fin timestamptz)
returns jsonb
language sql
stable
security definer
set search_path = public
as $fn$
  with p as (select * from public.parametres_gamification where restaurant_id = p_restaurant),
  cmd as (
    select c.* from public.commandes c
    where c.restaurant_id = p_restaurant and c.statut <> 'annulee'
    and c.created_at >= p_debut and c.created_at < p_fin
  ),
  vendeurs as (
    select c.cree_par_id as id, count(*)::int as nb_commandes, round(sum(c.total_cfa))::bigint as ca
    from cmd c group by c.cree_par_id
  ),
  additionnel as (
    select c.cree_par_id as id,
           sum(lc.quantite)::int as quantite,
           round(sum(lc.quantite * lc.prix_unitaire_cfa))::bigint as ca
    from cmd c
    join public.lignes_commande lc on lc.commande_id = c.id
    join public.produits pr on pr.id = lc.produit_id
    where pr.activite_id = any ((select activites_challenge from p)::uuid[])
    group by c.cree_par_id
  ),
  par_activite as (
    select c.cree_par_id as id, a.id as activite_id, a.nom as activite, sum(lc.quantite)::int as quantite
    from cmd c
    join public.lignes_commande lc on lc.commande_id = c.id
    join public.produits pr on pr.id = lc.produit_id
    join public.me_activites a on a.id = pr.activite_id
    where a.id = any ((select activites_challenge from p)::uuid[])
    group by c.cree_par_id, a.id, a.nom
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', u.id, 'nom', u.nom, 'role', u.role,
           'nb_commandes', vd.nb_commandes, 'ca', vd.ca,
           'ventes_additionnelles', coalesce(ad.quantite, 0),
           'ca_additionnel', coalesce(ad.ca, 0),
           'par_activite', coalesce((
             select jsonb_agg(jsonb_build_object('activite_id', pa.activite_id, 'activite', pa.activite, 'quantite', pa.quantite))
             from par_activite pa where pa.id = u.id
           ), '[]'::jsonb)
         ) order by coalesce(ad.quantite, 0) desc, vd.ca desc), '[]'::jsonb)
  from vendeurs vd
  join public.utilisateurs u on u.id = vd.id
  left join additionnel ad on ad.id = vd.id
  where u.role::text in ('serveuse', 'brochettier')
$fn$;

create or replace function public.challenge_equipe(p_periode text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_debut timestamptz;
begin
  v := public.exiger_employe(array['serveuse', 'cuisinier', 'brochettier', 'manager', 'admin']);
  perform public.parametres_jeu(v.restaurant_id);
  v_debut := case p_periode
    when 'semaine' then date_trunc('week', now())
    when 'mois' then date_trunc('month', now())
    else null end;
  if v_debut is null then
    raise exception 'PERIODE_INVALIDE';
  end if;
  return jsonb_build_object(
    'debut', v_debut,
    'moi', v.id,
    'classement', public.performances_vendeurs(v.restaurant_id, v_debut, now())
  );
end;
$fn$;

-- p_mois : 'YYYY-MM'
create or replace function public.primes_du_mois(p_mois text)
returns jsonb
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  p public.parametres_gamification%rowtype;
  v_debut timestamptz;
  v_perf jsonb;
  v_suggestions jsonb := '[]'::jsonb;
  v_rang int := 0;
  x jsonb;
  a record;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  if p_mois is null or p_mois !~ '^[0-9]{4}-[0-9]{2}$' then
    raise exception 'PERIODE_INVALIDE';
  end if;
  p := public.parametres_jeu(v.restaurant_id);
  v_debut := to_date(p_mois || '-01', 'YYYY-MM-DD')::timestamptz;
  v_perf := public.performances_vendeurs(v.restaurant_id, v_debut, v_debut + interval '1 month');

  -- Podium des ventes additionnelles
  for x in select * from jsonb_array_elements(v_perf) loop
    exit when v_rang >= 3;
    if (x ->> 'ventes_additionnelles')::int <= 0 then
      exit;
    end if;
    v_rang := v_rang + 1;
    v_suggestions := v_suggestions || jsonb_build_array(jsonb_build_object(
      'utilisateur_id', x ->> 'id', 'nom', x ->> 'nom',
      'montant', case v_rang when 1 then p.prime_or when 2 then p.prime_argent else p.prime_bronze end,
      'motif', case v_rang
        when 1 then 'Serveuse du mois : 1re aux ventes additionnelles (' || (x ->> 'ventes_additionnelles') || ')'
        when 2 then '2e aux ventes additionnelles (' || (x ->> 'ventes_additionnelles') || ')'
        else '3e aux ventes additionnelles (' || (x ->> 'ventes_additionnelles') || ')' end
    ));
  end loop;

  -- Meilleur vendeur de chaque activite challenge
  if p.prime_categorie > 0 then
    for a in
      select distinct on (e.value ->> 'activite_id')
             e.value ->> 'activite' as activite, u.value ->> 'id' as uid, u.value ->> 'nom' as nom,
             (e.value ->> 'quantite')::int as q
      from jsonb_array_elements(v_perf) u,
           jsonb_array_elements(u.value -> 'par_activite') e
      order by e.value ->> 'activite_id', (e.value ->> 'quantite')::int desc
    loop
      if a.q > 0 then
        v_suggestions := v_suggestions || jsonb_build_array(jsonb_build_object(
          'utilisateur_id', a.uid, 'nom', a.nom, 'montant', p.prime_categorie,
          'motif', 'Meilleure vente ' || a.activite || ' du mois (' || a.q || ')'
        ));
      end if;
    end loop;
  end if;

  return jsonb_build_object(
    'mois', p_mois,
    'suggestions', v_suggestions,
    'validees', coalesce((
      select jsonb_agg(jsonb_build_object(
               'utilisateur_id', pr.utilisateur_id, 'nom', u.nom, 'montant', pr.montant, 'motif', pr.motif,
               'valide_le', pr.valide_le, 'valide_par', vp.nom
             ) order by pr.montant desc)
      from public.primes pr
      join public.utilisateurs u on u.id = pr.utilisateur_id
      left join public.utilisateurs vp on vp.id = pr.valide_par_id
      where pr.restaurant_id = v.restaurant_id and pr.mois = p_mois
    ), '[]'::jsonb)
  );
end;
$fn$;

-- p_primes : [{"utilisateur_id": "...", "montant": 2500, "motif": "..."}]
create or replace function public.valider_primes(p_mois text, p_primes jsonb)
returns void
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  if p_mois is null or p_mois !~ '^[0-9]{4}-[0-9]{2}$' then
    raise exception 'PERIODE_INVALIDE';
  end if;
  if p_primes is null or jsonb_typeof(p_primes) <> 'array' then
    raise exception 'MONTANT_INVALIDE';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_primes) x
    where (x ->> 'montant') is null or (x ->> 'montant')::numeric < 0
    or not exists (
      select 1 from public.utilisateurs u
      where u.id = (x ->> 'utilisateur_id')::uuid and u.restaurant_id = v.restaurant_id
    )
  ) then
    raise exception 'MONTANT_INVALIDE';
  end if;

  delete from public.primes where restaurant_id = v.restaurant_id and mois = p_mois;
  insert into public.primes (restaurant_id, mois, utilisateur_id, montant, motif, valide_par_id)
  select v.restaurant_id, p_mois, (x ->> 'utilisateur_id')::uuid, round((x ->> 'montant')::numeric)::bigint,
         left(coalesce(nullif(btrim(x ->> 'motif'), ''), 'Prime du mois'), 200), v.id
  from jsonb_array_elements(p_primes) x
  where (x ->> 'montant')::numeric > 0;
end;
$fn$;

revoke execute on function public.parametres_jeu(uuid) from public, anon, authenticated;
revoke execute on function public.performances_vendeurs(uuid, timestamptz, timestamptz) from public, anon, authenticated;

revoke execute on function public.lire_parametres_gamification() from public, anon;
revoke execute on function public.definir_parametres_gamification(bigint, bigint, bigint, uuid[], bigint, bigint, bigint, bigint) from public, anon;
revoke execute on function public.progression_objectifs() from public, anon;
revoke execute on function public.challenge_equipe(text) from public, anon;
revoke execute on function public.primes_du_mois(text) from public, anon;
revoke execute on function public.valider_primes(text, jsonb) from public, anon;
grant execute on function public.lire_parametres_gamification() to authenticated;
grant execute on function public.definir_parametres_gamification(bigint, bigint, bigint, uuid[], bigint, bigint, bigint, bigint) to authenticated;
grant execute on function public.progression_objectifs() to authenticated;
grant execute on function public.challenge_equipe(text) to authenticated;
grant execute on function public.primes_du_mois(text) to authenticated;
grant execute on function public.valider_primes(text, jsonb) to authenticated;

commit;

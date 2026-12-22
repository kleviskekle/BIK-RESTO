-- 091 - Défis à bonus pour les serveuses (« chemin des défis »)
-- ---------------------------------------------------------------------------
-- Le gérant ou l'admin crée des défis en cours de journée, par exemple
-- « 10 SHAWARMA entre 19 h et 20 h = 1 000 F » ou « 20 AWOYO de 15 h à 20 h ».
-- Chaque serveuse voit ses défis du jour comme un chemin (fait / en cours /
-- à venir, coffre au bout) sur ses écrans de commande, avec des rappels
-- « encore 3 pour gagner 1 000 F ».
--
-- Comptage : quantités des lignes à prix > 0 des produits du défi, dans les
-- commandes non annulées créées par la serveuse pendant le créneau
-- (created_at dans [debut, fin[). La commande compte dès qu'elle est envoyée,
-- sans attendre l'encaissement.
--
-- Gain : automatique, dès que l'objectif est atteint (déclencheur différé
-- sur commandes et lignes_commande, comme le pourboire 081). Le bonus est
-- crédité dans le portefeuille Pourboire (ligne « ajustement »), donc il
-- apparaît dans le solde de la serveuse et dans la Paie serveuses (084), et se
-- paie avec le reste. Si une commande est annulée et que la serveuse repasse
-- sous l'objectif, le bonus est retiré (ajustement négatif) ; il revient si
-- elle l'atteint de nouveau. « Collecter » côté serveuse ne fait que marquer
-- le gain comme vu (animation du coffre) : un bonus gagné n'est jamais perdu.
--
-- Deux modes :
--   chacune  : toute serveuse qui atteint l'objectif gagne le bonus (défaut) ;
--   premiere : seule la première qui l'atteint gagne (course).
-- Un défi peut viser toutes les serveuses ou une seule.
--
-- Nouvelles tables (RLS activé, sans politique : accès par les fonctions
-- ci-dessous). Seule table existante touchée : pourboire_transactions
-- (insertion de lignes « ajustement », type déjà autorisé). Relançable.
-- ---------------------------------------------------------------------------

begin;

create table if not exists public.defis (
  id             uuid primary key default gen_random_uuid(),
  restaurant_id  uuid not null references public.restaurants(id) on delete cascade,
  titre          text not null default '' check (length(titre) <= 80),
  quantite       integer not null check (quantite between 1 and 1000),
  debut          timestamptz not null,
  fin            timestamptz not null,
  bonus_cfa      integer not null check (bonus_cfa between 0 and 100000),
  mode           text not null default 'chacune' check (mode in ('chacune', 'premiere')),
  utilisateur_id uuid references public.utilisateurs(id) on delete cascade,
  actif          boolean not null default true,
  cree_par_id    uuid references public.utilisateurs(id) on delete set null,
  cree_le        timestamptz not null default now(),
  check (fin > debut and fin - debut <= interval '7 days')
);
create index if not exists defis_restaurant_fin_idx on public.defis (restaurant_id, fin desc);

create table if not exists public.defi_produits (
  defi_id    uuid not null references public.defis(id) on delete cascade,
  produit_id uuid not null references public.produits(id) on delete cascade,
  primary key (defi_id, produit_id)
);
create index if not exists defi_produits_produit_idx on public.defi_produits (produit_id);

create table if not exists public.defi_gains (
  defi_id        uuid not null references public.defis(id) on delete cascade,
  utilisateur_id uuid not null references public.utilisateurs(id) on delete cascade,
  restaurant_id  uuid not null references public.restaurants(id) on delete cascade,
  statut         text not null check (statut in ('gagne', 'retire')),
  bonus_cfa      integer not null,
  gagne_le       timestamptz not null default now(),
  vu_le          timestamptz,
  modifie_le     timestamptz not null default now(),
  primary key (defi_id, utilisateur_id)
);
create index if not exists defi_gains_utilisateur_idx on public.defi_gains (utilisateur_id, gagne_le desc);

alter table public.defis enable row level security;
alter table public.defi_produits enable row level security;
alter table public.defi_gains enable row level security;

-- ---------------------------------------------------------------------------
-- Ventes d'une serveuse pour un défi.
-- ---------------------------------------------------------------------------
create or replace function public.defi_vendus(p_defi_id uuid, p_utilisateur_id uuid)
returns integer
language sql stable security definer set search_path = public
as $fn$
  select coalesce(sum(l.quantite), 0)::int
  from public.defis d
  join public.commandes c
    on c.restaurant_id = d.restaurant_id
   and c.cree_par_id = p_utilisateur_id
   and c.created_at >= d.debut and c.created_at < d.fin
   and c.statut <> 'annulee'
  join public.lignes_commande l on l.commande_id = c.id and l.prix_unitaire_cfa > 0
  join public.defi_produits dp on dp.defi_id = d.id and dp.produit_id = l.produit_id
  where d.id = p_defi_id;
$fn$;

-- Libellé court : « 10 × 🌯 SHAWARMA (19:00–20:00) ».
create or replace function public.defi_libelle(p_defi_id uuid)
returns text
language sql stable security definer set search_path = public
as $fn$
  select coalesce(nullif(trim(d.titre), ''),
           d.quantite || ' × ' || coalesce((
             select string_agg(p.nom, ', ' order by p.nom)
             from (select p.nom from public.defi_produits dp
                   join public.produits p on p.id = dp.produit_id
                   where dp.defi_id = d.id order by p.nom limit 3) p), '?')
           || case when (select count(*) from public.defi_produits dp where dp.defi_id = d.id) > 3
                   then '…' else '' end)
         || ' (' || to_char(d.debut at time zone 'Africa/Lome', 'HH24:MI')
         || '–' || to_char(d.fin at time zone 'Africa/Lome', 'HH24:MI') || ')'
  from public.defis d where d.id = p_defi_id;
$fn$;

-- ---------------------------------------------------------------------------
-- Évalue un défi pour une serveuse : crédite ou retire le bonus.
-- ---------------------------------------------------------------------------
create or replace function public.defi_evaluer(p_defi_id uuid, p_utilisateur_id uuid)
returns void
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  d        public.defis%rowtype;
  g        public.defi_gains%rowtype;
  v_vendus int;
begin
  -- Un défi à la fois : deux encaissements simultanés en mode « premiere »
  -- ne peuvent pas gagner tous les deux.
  perform pg_advisory_xact_lock(hashtext('defi:' || p_defi_id::text));

  select * into d from public.defis where id = p_defi_id;
  if not found or not d.actif then
    return;
  end if;
  if d.utilisateur_id is not null and d.utilisateur_id <> p_utilisateur_id then
    return;
  end if;
  if not exists (select 1 from public.utilisateurs u
                 where u.id = p_utilisateur_id and u.restaurant_id = d.restaurant_id
                   and u.role::text = 'serveuse') then
    return;
  end if;

  v_vendus := public.defi_vendus(d.id, p_utilisateur_id);
  select * into g from public.defi_gains
   where defi_id = d.id and utilisateur_id = p_utilisateur_id for update;

  if v_vendus >= d.quantite and (not found or g.statut = 'retire') then
    if d.mode = 'premiere' and exists (
         select 1 from public.defi_gains x
         where x.defi_id = d.id and x.statut = 'gagne' and x.utilisateur_id <> p_utilisateur_id) then
      return;
    end if;
    insert into public.defi_gains (defi_id, utilisateur_id, restaurant_id, statut, bonus_cfa, gagne_le, vu_le, modifie_le)
    values (d.id, p_utilisateur_id, d.restaurant_id, 'gagne', d.bonus_cfa, now(), null, now())
    on conflict (defi_id, utilisateur_id) do update
      set statut = 'gagne', bonus_cfa = excluded.bonus_cfa, gagne_le = now(), vu_le = null, modifie_le = now();
    if d.bonus_cfa > 0 then
      insert into public.pourboire_transactions
        (utilisateur_id, restaurant_id, type, montant_cfa, description)
      values (p_utilisateur_id, d.restaurant_id, 'ajustement', d.bonus_cfa,
              'Bonus défi : ' || public.defi_libelle(d.id));
    end if;
  elsif v_vendus < d.quantite and found and g.statut = 'gagne' then
    update public.defi_gains set statut = 'retire', modifie_le = now()
     where defi_id = d.id and utilisateur_id = p_utilisateur_id;
    if g.bonus_cfa > 0 then
      insert into public.pourboire_transactions
        (utilisateur_id, restaurant_id, type, montant_cfa, description)
      values (p_utilisateur_id, d.restaurant_id, 'ajustement', -g.bonus_cfa,
              'Bonus défi retiré (commande annulée) : ' || public.defi_libelle(d.id));
    end if;
  end if;
end;
$fn$;

-- Défis touchés par une commande (créneau et serveuse).
create or replace function public.defis_synchroniser_commande(p_commande_id uuid)
returns void
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  c public.commandes%rowtype;
  d record;
begin
  select * into c from public.commandes where id = p_commande_id;
  if not found or c.cree_par_id is null then
    return;
  end if;
  for d in
    select x.id from public.defis x
    where x.restaurant_id = c.restaurant_id and x.actif
      and c.created_at >= x.debut and c.created_at < x.fin
      and (x.utilisateur_id is null or x.utilisateur_id = c.cree_par_id)
  loop
    perform public.defi_evaluer(d.id, c.cree_par_id);
  end loop;
end;
$fn$;

create or replace function public.trg_defis_commande()
returns trigger
language plpgsql security definer set search_path = public
as $fn$
begin
  perform public.defis_synchroniser_commande(new.id);
  return null;
exception when others then
  raise warning 'trg_defis_commande %: %', new.id, sqlerrm;
  return null;
end;
$fn$;

create or replace function public.trg_defis_ligne()
returns trigger
language plpgsql security definer set search_path = public
as $fn$
declare
  v_id uuid := case when tg_op = 'DELETE' then old.commande_id else new.commande_id end;
begin
  perform public.defis_synchroniser_commande(v_id);
  if tg_op = 'UPDATE' and old.commande_id is distinct from new.commande_id then
    perform public.defis_synchroniser_commande(old.commande_id);
  end if;
  return null;
exception when others then
  raise warning 'trg_defis_ligne %: %', v_id, sqlerrm;
  return null;
end;
$fn$;

-- Différés : vente_directe_express insère la commande avant ses lignes.
drop trigger if exists trg_defis_commande on public.commandes;
create constraint trigger trg_defis_commande
  after insert or update of statut on public.commandes
  deferrable initially deferred
  for each row execute function public.trg_defis_commande();

drop trigger if exists trg_defis_ligne on public.lignes_commande;
create constraint trigger trg_defis_ligne
  after insert or update of quantite, produit_id, prix_unitaire_cfa or delete on public.lignes_commande
  deferrable initially deferred
  for each row execute function public.trg_defis_ligne();

-- ---------------------------------------------------------------------------
-- Établissement visé (même règle que 089/090).
-- ---------------------------------------------------------------------------
create or replace function public.defis_restaurant(v public.utilisateurs, p_restaurant_id uuid)
returns uuid
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v_rest_id uuid := coalesce(p_restaurant_id, v.restaurant_id);
begin
  if v_rest_id <> v.restaurant_id then
    if v.role::text not in ('manager', 'admin') or (
      v.role::text <> 'admin' and not exists (
        select 1 from public.acces_restaurants
        where utilisateur_id = v.id and restaurant_id = v_rest_id)
    ) then
      raise exception 'Accès refusé à cet établissement';
    end if;
  end if;
  return v_rest_id;
end;
$fn$;

-- Détail d'un défi en JSON (produits, horaires, mode).
create or replace function public.defi_json(d public.defis)
returns jsonb
language sql stable security definer set search_path = public
as $fn$
  select jsonb_build_object(
    'id', d.id,
    'titre', d.titre,
    'libelle', public.defi_libelle(d.id),
    'quantite', d.quantite,
    'debut', d.debut,
    'fin', d.fin,
    'bonus_cfa', d.bonus_cfa,
    'mode', d.mode,
    'actif', d.actif,
    'utilisateur_id', d.utilisateur_id,
    'produits', coalesce((
      select jsonb_agg(jsonb_build_object('id', p.id, 'nom', p.nom) order by p.nom)
      from public.defi_produits dp join public.produits p on p.id = dp.produit_id
      where dp.defi_id = d.id), '[]'::jsonb)
  );
$fn$;

-- ---------------------------------------------------------------------------
-- Serveuse : ses défis du jour (Africa/Lome), dans l'ordre du chemin.
-- ---------------------------------------------------------------------------
create or replace function public.mes_defis()
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v       public.utilisateurs%rowtype;
  v_debut timestamptz := date_trunc('day', now() at time zone 'Africa/Lome') at time zone 'Africa/Lome';
  v_fin   timestamptz := v_debut + interval '1 day';
begin
  v := public.exiger_employe(array['serveuse', 'manager', 'admin', 'brochettier']);

  return jsonb_build_object(
    'maintenant', now(),
    'eligible', v.role::text = 'serveuse',
    'defis', coalesce((
      select jsonb_agg(x.j order by x.debut, x.fin, x.id)
      from (
        select d.debut, d.fin, d.id,
               public.defi_json(d) || jsonb_build_object(
                 'vendus', public.defi_vendus(d.id, v.id),
                 'gagne', coalesce(g.statut = 'gagne', false),
                 'gagne_le', case when g.statut = 'gagne' then g.gagne_le end,
                 'vu', g.vu_le is not null,
                 'bonus_gagne_cfa', case when g.statut = 'gagne' then g.bonus_cfa else 0 end,
                 'gagnante', (
                   select coalesce(nullif(trim(u.prenom), ''), u.nom)
                   from public.defi_gains x join public.utilisateurs u on u.id = x.utilisateur_id
                   where d.mode = 'premiere' and x.defi_id = d.id and x.statut = 'gagne'
                     and x.utilisateur_id <> v.id
                   limit 1)
               ) as j
        from public.defis d
        left join public.defi_gains g on g.defi_id = d.id and g.utilisateur_id = v.id
        where d.restaurant_id = v.restaurant_id
          and d.debut < v_fin and d.fin > v_debut
          and (d.utilisateur_id is null or d.utilisateur_id = v.id)
          and (d.actif or g.statut = 'gagne')
      ) x), '[]'::jsonb),
    'bonus_jour_cfa', coalesce((
      select sum(g.bonus_cfa) from public.defi_gains g join public.defis d on d.id = g.defi_id
      where g.utilisateur_id = v.id and g.statut = 'gagne'
        and d.debut < v_fin and d.fin > v_debut), 0)::int
  );
end;
$fn$;

-- « Collecter » : marque les gains comme vus (aucun effet sur l'argent).
create or replace function public.collecter_defi(p_defi_id uuid)
returns void
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['serveuse', 'manager', 'admin', 'brochettier']);
  update public.defi_gains set vu_le = now()
   where defi_id = p_defi_id and utilisateur_id = v.id and vu_le is null;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- Gérant / admin.
-- ---------------------------------------------------------------------------

-- Défis d'un jour avec l'avancement de chaque serveuse, + catalogue et
-- serveuses pour le formulaire de création.
create or replace function public.defis_equipe(p_jour date default null, p_restaurant_id uuid default null)
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v         public.utilisateurs%rowtype;
  v_rest_id uuid;
  v_jour    date := coalesce(p_jour, (now() at time zone 'Africa/Lome')::date);
  v_debut   timestamptz;
  v_fin     timestamptz;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  v_rest_id := public.defis_restaurant(v, p_restaurant_id);
  v_debut := v_jour::timestamp at time zone 'Africa/Lome';
  v_fin := v_debut + interval '1 day';

  return jsonb_build_object(
    'restaurant_id', v_rest_id,
    'jour', v_jour,
    'maintenant', now(),
    'defis', coalesce((
      select jsonb_agg(public.defi_json(d) || jsonb_build_object(
               'serveuses', coalesce((
                 select jsonb_agg(jsonb_build_object(
                          'id', u.id,
                          'nom', coalesce(nullif(trim(concat_ws(' ', u.prenom, u.nom_famille)), ''), u.nom),
                          'vendus', public.defi_vendus(d.id, u.id),
                          'gagne', coalesce(g.statut = 'gagne', false),
                          'gagne_le', case when g.statut = 'gagne' then g.gagne_le end)
                        order by coalesce(g.statut = 'gagne', false) desc, public.defi_vendus(d.id, u.id) desc, u.nom)
                 from public.utilisateurs u
                 left join public.defi_gains g on g.defi_id = d.id and g.utilisateur_id = u.id
                 where u.restaurant_id = d.restaurant_id and u.role::text = 'serveuse'
                   and (coalesce(u.actif, true) or g.statut is not null)
                   and (d.utilisateur_id is null or d.utilisateur_id = u.id)), '[]'::jsonb),
               'bonus_verses_cfa', coalesce((
                 select sum(g.bonus_cfa) from public.defi_gains g
                 where g.defi_id = d.id and g.statut = 'gagne'), 0)
             ) order by d.debut, d.fin, d.id)
      from public.defis d
      where d.restaurant_id = v_rest_id and d.debut < v_fin and d.fin > v_debut), '[]'::jsonb),
    'serveuses', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', u.id,
               'nom', coalesce(nullif(trim(concat_ws(' ', u.prenom, u.nom_famille)), ''), u.nom))
             order by u.nom)
      from public.utilisateurs u
      where u.restaurant_id = v_rest_id and u.role::text = 'serveuse' and coalesce(u.actif, true)), '[]'::jsonb),
    'produits', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', p.id, 'nom', p.nom, 'prix', p.prix_vente_cfa, 'activite', a.nom)
             order by a.nom, p.nom)
      from public.produits p
      join public.me_activites a on a.id = p.activite_id
      where a.restaurant_id = v_rest_id and coalesce(a.visible_service, true)
        and not coalesce(p.archive, false) and coalesce(p.en_vente, true)
        and coalesce(p.prix_vente_cfa, 0) > 0), '[]'::jsonb)
  );
end;
$fn$;

-- Crée un défi. Heures « HH:MM » à Lomé ; une fin avant le début passe au
-- lendemain (créneau qui traverse minuit). Les ventes déjà faites dans le
-- créneau comptent tout de suite.
create or replace function public.creer_defi(
  p_produit_ids    uuid[],
  p_quantite       integer,
  p_jour           date,
  p_heure_debut    text,
  p_heure_fin      text,
  p_bonus_cfa      integer,
  p_mode           text default 'chacune',
  p_utilisateur_id uuid default null,
  p_titre          text default '',
  p_restaurant_id  uuid default null)
returns jsonb
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  v         public.utilisateurs%rowtype;
  v_rest_id uuid;
  v_debut   timestamptz;
  v_fin     timestamptz;
  v_id      uuid;
  v_nb      int;
  s         record;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  v_rest_id := public.defis_restaurant(v, p_restaurant_id);

  if p_heure_debut !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or p_heure_fin !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then
    raise exception 'Heure invalide (format HH:MM)';
  end if;
  if coalesce(p_quantite, 0) not between 1 and 1000 then
    raise exception 'Quantité entre 1 et 1000';
  end if;
  if coalesce(p_bonus_cfa, -1) not between 0 and 100000 then
    raise exception 'Bonus entre 0 et 100 000 FCFA';
  end if;
  if coalesce(p_mode, 'chacune') not in ('chacune', 'premiere') then
    raise exception 'Mode inconnu';
  end if;

  v_debut := (coalesce(p_jour, (now() at time zone 'Africa/Lome')::date) + p_heure_debut::time) at time zone 'Africa/Lome';
  v_fin := (coalesce(p_jour, (now() at time zone 'Africa/Lome')::date) + p_heure_fin::time) at time zone 'Africa/Lome';
  if v_fin <= v_debut then
    v_fin := v_fin + interval '1 day';
  end if;
  if v_fin <= now() then
    raise exception 'Ce créneau est déjà terminé';
  end if;

  select count(*) into v_nb
  from public.produits p join public.me_activites a on a.id = p.activite_id
  where p.id = any(coalesce(p_produit_ids, '{}')) and a.restaurant_id = v_rest_id;
  if v_nb = 0 or v_nb <> cardinality(array(select distinct unnest(p_produit_ids))) then
    raise exception 'Choisissez au moins un produit de cet établissement';
  end if;

  if p_utilisateur_id is not null and not exists (
       select 1 from public.utilisateurs u
       where u.id = p_utilisateur_id and u.restaurant_id = v_rest_id and u.role::text = 'serveuse') then
    raise exception 'Serveuse inconnue dans cet établissement';
  end if;

  insert into public.defis (restaurant_id, titre, quantite, debut, fin, bonus_cfa, mode, utilisateur_id, cree_par_id)
  values (v_rest_id, left(trim(coalesce(p_titre, '')), 80), p_quantite, v_debut, v_fin, p_bonus_cfa,
          coalesce(p_mode, 'chacune'), p_utilisateur_id, v.id)
  returning id into v_id;

  insert into public.defi_produits (defi_id, produit_id)
  select distinct v_id, x from unnest(p_produit_ids) x;

  -- Ventes déjà faites dans le créneau (défi créé en cours de route).
  for s in
    select u.id from public.utilisateurs u
    where u.restaurant_id = v_rest_id and u.role::text = 'serveuse'
      and (p_utilisateur_id is null or u.id = p_utilisateur_id)
  loop
    perform public.defi_evaluer(v_id, s.id);
  end loop;

  return public.defi_json((select d from public.defis d where d.id = v_id));
end;
$fn$;

-- Arrête un défi. Pas encore commencé et sans gagnante : supprimé.
-- Sinon il reste visible, ne compte plus ; les bonus déjà gagnés restent.
create or replace function public.arreter_defi(p_defi_id uuid, p_restaurant_id uuid default null)
returns void
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  v         public.utilisateurs%rowtype;
  v_rest_id uuid;
  d         public.defis%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  v_rest_id := public.defis_restaurant(v, p_restaurant_id);
  select * into d from public.defis where id = p_defi_id and restaurant_id = v_rest_id;
  if not found then
    raise exception 'Défi introuvable';
  end if;
  if d.debut > now() and not exists (select 1 from public.defi_gains g where g.defi_id = d.id) then
    delete from public.defis where id = d.id;
  else
    update public.defis set actif = false where id = d.id;
  end if;
end;
$fn$;

revoke execute on function public.defi_vendus(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.defi_libelle(uuid) from public, anon, authenticated;
revoke execute on function public.defi_evaluer(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.defis_synchroniser_commande(uuid) from public, anon, authenticated;
revoke execute on function public.defis_restaurant(public.utilisateurs, uuid) from public, anon, authenticated;
revoke execute on function public.defi_json(public.defis) from public, anon, authenticated;
revoke execute on function public.trg_defis_commande() from public, anon, authenticated;
revoke execute on function public.trg_defis_ligne() from public, anon, authenticated;
revoke execute on function public.mes_defis() from public, anon;
revoke execute on function public.collecter_defi(uuid) from public, anon;
revoke execute on function public.defis_equipe(date, uuid) from public, anon;
revoke execute on function public.creer_defi(uuid[], integer, date, text, text, integer, text, uuid, text, uuid) from public, anon;
revoke execute on function public.arreter_defi(uuid, uuid) from public, anon;
grant execute on function public.mes_defis() to authenticated;
grant execute on function public.collecter_defi(uuid) to authenticated;
grant execute on function public.defis_equipe(date, uuid) to authenticated;
grant execute on function public.creer_defi(uuid[], integer, date, text, text, integer, text, uuid, text, uuid) to authenticated;
grant execute on function public.arreter_defi(uuid, uuid) to authenticated;

commit;

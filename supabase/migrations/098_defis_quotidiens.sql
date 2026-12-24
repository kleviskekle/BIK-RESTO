-- 098 - Défis permanents : un défi se répète chaque jour jusqu'à la pause
-- ---------------------------------------------------------------------------
-- Demande du 24 déc. : « une fois créé, ça prend effet jusqu'à la mise en
-- pause ». Le gérant ou l'admin crée un défi « chaque jour » (par défaut dans
-- l'app) : même produits, même objectif, même créneau, même bonus, tous les
-- jours, jusqu'à ce que l'un d'eux le mette en pause. Il peut le reprendre ou
-- le supprimer.
--
-- Fonctionnement : le défi permanent est un modèle (defis_quotidiens). Chaque
-- jour, le défi du jour est créé tout seul dans defis à partir du modèle, au
-- premier besoin (première commande, ouverture de l'app par une serveuse ou
-- par le gérant). Tout le reste (comptage, paliers, course, gains crédités
-- dans le Pourboire, retrait si annulation) reste celui de 092, jour par jour.
-- Créneau qui traverse minuit : le défi appartient au jour où il commence.
--
-- Pause : le défi du jour s'arrête (pas encore commencé et sans gain :
-- supprimé ; sinon il ne compte plus, les bonus déjà gagnés restent) et plus
-- aucun défi n'est créé. Reprise : le défi du jour revient s'il n'est pas
-- terminé. Un défi créé ou repris après la fin du créneau du jour commence le
-- lendemain (jamais de bonus pour des ventes faites avant).
--
-- Nouvelles tables (RLS activé, sans politique). Table existante touchée :
-- defis (colonnes quotidien_id et jour, nulles pour les défis d'un jour).
-- Fonctions 092 remplacées : defi_json, defis_synchroniser_commande,
-- mes_defis, defis_equipe (deviennent « volatile » pour créer le défi du
-- jour), creer_defi (paramètre p_chaque_jour ajouté, défaut : non, les
-- anciens appels marchent toujours). Relançable.
-- ---------------------------------------------------------------------------

begin;

create table if not exists public.defis_quotidiens (
  id             uuid primary key default gen_random_uuid(),
  restaurant_id  uuid not null references public.restaurants(id) on delete cascade,
  titre          text not null default '' check (length(titre) <= 80),
  quantite       integer not null check (quantite between 1 and 1000),
  heure_debut    time not null,
  heure_fin      time not null,
  bonus_cfa      integer not null check (bonus_cfa between 0 and 100000),
  mode           text not null default 'chacune' check (mode in ('chacune', 'premiere')),
  paliers        jsonb not null default '[]'::jsonb check (jsonb_typeof(paliers) = 'array'),
  utilisateur_id uuid references public.utilisateurs(id) on delete cascade,
  en_pause       boolean not null default false,
  -- Création ou dernière reprise : aucun défi du jour dont le créneau finit avant.
  actif_depuis   timestamptz not null default now(),
  cree_par_id    uuid references public.utilisateurs(id) on delete set null,
  cree_le        timestamptz not null default now(),
  modifie_par_id uuid references public.utilisateurs(id) on delete set null,
  modifie_le     timestamptz not null default now(),
  check (heure_fin <> heure_debut)
);
create index if not exists defis_quotidiens_restaurant_idx on public.defis_quotidiens (restaurant_id) where not en_pause;

create table if not exists public.defi_quotidien_produits (
  quotidien_id uuid not null references public.defis_quotidiens(id) on delete cascade,
  produit_id   uuid not null references public.produits(id) on delete cascade,
  primary key (quotidien_id, produit_id)
);

alter table public.defis_quotidiens enable row level security;
alter table public.defi_quotidien_produits enable row level security;

alter table public.defis add column if not exists quotidien_id uuid references public.defis_quotidiens(id) on delete set null;
alter table public.defis add column if not exists jour date;
create unique index if not exists defis_quotidien_jour_uq on public.defis (quotidien_id, jour) where quotidien_id is not null;

-- ---------------------------------------------------------------------------
-- Créneau d'un défi permanent pour un jour donné (heures de Lomé).
-- ---------------------------------------------------------------------------
create or replace function public.defi_quotidien_fenetre(q public.defis_quotidiens, p_jour date,
                                                          out debut timestamptz, out fin timestamptz)
language sql stable set search_path = public
as $fn$
  select (p_jour + q.heure_debut) at time zone 'Africa/Lome',
         (p_jour + q.heure_fin + case when q.heure_fin <= q.heure_debut then interval '1 day' else interval '0' end)
           at time zone 'Africa/Lome';
$fn$;

-- ---------------------------------------------------------------------------
-- Crée les défis du jour (et celui de la veille s'il traverse minuit et
-- n'est pas fini) à partir des défis permanents actifs. Sans effet s'ils
-- existent déjà ; rapide quand l'établissement n'a aucun défi permanent.
-- ---------------------------------------------------------------------------
create or replace function public.defis_generer(p_restaurant_id uuid)
returns void
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  v_aujourdhui date := (now() at time zone 'Africa/Lome')::date;
  q    public.defis_quotidiens%rowtype;
  j    date;
  f    record;
  v_id uuid;
  s    record;
begin
  if p_restaurant_id is null or not exists (
       select 1 from public.defis_quotidiens x where x.restaurant_id = p_restaurant_id and not x.en_pause) then
    return;
  end if;
  -- Déjà fait pour aujourd'hui ? (cas courant, sans verrou)
  if not exists (
       select 1 from public.defis_quotidiens x
       where x.restaurant_id = p_restaurant_id and not x.en_pause
         and not exists (select 1 from public.defis d where d.quotidien_id = x.id and d.jour = v_aujourdhui)
         and (public.defi_quotidien_fenetre(x, v_aujourdhui)).fin > x.actif_depuis)
     and not exists (
       select 1 from public.defis_quotidiens x
       where x.restaurant_id = p_restaurant_id and not x.en_pause and x.heure_fin <= x.heure_debut
         and not exists (select 1 from public.defis d where d.quotidien_id = x.id and d.jour = v_aujourdhui - 1)
         and (public.defi_quotidien_fenetre(x, v_aujourdhui - 1)).fin > greatest(now(), x.actif_depuis)) then
    return;
  end if;

  perform pg_advisory_xact_lock(hashtext('defis_generer:' || p_restaurant_id::text));

  for q in
    select * from public.defis_quotidiens x
    where x.restaurant_id = p_restaurant_id and not x.en_pause
    order by x.cree_le
  loop
    foreach j in array array[v_aujourdhui - 1, v_aujourdhui] loop
      select * into f from public.defi_quotidien_fenetre(q, j);
      continue when f.fin <= q.actif_depuis;
      -- La veille : seulement un créneau de nuit encore en cours.
      continue when j < v_aujourdhui and f.fin <= now();
      continue when exists (select 1 from public.defis d where d.quotidien_id = q.id and d.jour = j);
      continue when not exists (select 1 from public.defi_quotidien_produits p where p.quotidien_id = q.id);

      v_id := null;
      insert into public.defis (restaurant_id, titre, quantite, debut, fin, bonus_cfa, mode, paliers,
                                utilisateur_id, cree_par_id, quotidien_id, jour)
      values (q.restaurant_id, q.titre, q.quantite, f.debut, f.fin, q.bonus_cfa, q.mode, q.paliers,
              q.utilisateur_id, q.cree_par_id, q.id, j)
      on conflict do nothing
      returning id into v_id;
      continue when v_id is null;

      insert into public.defi_produits (defi_id, produit_id)
      select v_id, p.produit_id from public.defi_quotidien_produits p where p.quotidien_id = q.id;

      -- Créneau déjà commencé : les ventes faites depuis le début comptent.
      if f.debut < now() then
        for s in
          select u.id from public.utilisateurs u
          where u.restaurant_id = q.restaurant_id and u.role::text = 'serveuse'
            and (q.utilisateur_id is null or u.id = q.utilisateur_id)
        loop
          perform public.defi_evaluer(v_id, s.id);
        end loop;
      end if;
    end loop;
  end loop;
end;
$fn$;

-- Arrête les défis du jour encore ouverts d'un défi permanent (même règle
-- que arreter_defi : pas commencé et sans gain = supprimé).
create or replace function public.defis_quotidien_arreter_jour(p_quotidien_id uuid)
returns void
language plpgsql volatile security definer set search_path = public
as $fn$
begin
  delete from public.defis d
   where d.quotidien_id = p_quotidien_id and d.debut > now()
     and not exists (select 1 from public.defi_gains g where g.defi_id = d.id);
  update public.defis set actif = false
   where quotidien_id = p_quotidien_id and actif and fin > now();
end;
$fn$;

-- ---------------------------------------------------------------------------
-- 092 : le JSON d'un défi dit s'il vient d'un défi permanent.
-- ---------------------------------------------------------------------------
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
    'paliers', coalesce((
      select jsonb_agg(jsonb_build_object('quantite', p.seuil, 'bonus_cfa', p.bonus_cfa) order by p.seuil)
      from public.defi_paliers(d) p where not p.final), '[]'::jsonb),
    'actif', d.actif,
    'utilisateur_id', d.utilisateur_id,
    'quotidien_id', d.quotidien_id,
    'chaque_jour', d.quotidien_id is not null,
    'produits', coalesce((
      select jsonb_agg(jsonb_build_object('id', p.id, 'nom', p.nom) order by p.nom)
      from public.defi_produits dp join public.produits p on p.id = dp.produit_id
      where dp.defi_id = d.id), '[]'::jsonb)
  );
$fn$;

create or replace function public.defi_quotidien_json(q public.defis_quotidiens)
returns jsonb
language sql stable security definer set search_path = public
as $fn$
  select jsonb_build_object(
    'id', q.id,
    'titre', q.titre,
    'quantite', q.quantite,
    'heure_debut', to_char(q.heure_debut, 'HH24:MI'),
    'heure_fin', to_char(q.heure_fin, 'HH24:MI'),
    'bonus_cfa', q.bonus_cfa,
    'mode', q.mode,
    'paliers', q.paliers,
    'utilisateur_id', q.utilisateur_id,
    'serveuse', (select coalesce(nullif(trim(concat_ws(' ', u.prenom, u.nom_famille)), ''), u.nom)
                 from public.utilisateurs u where u.id = q.utilisateur_id),
    'en_pause', q.en_pause,
    'cree_le', q.cree_le,
    'modifie_le', q.modifie_le,
    'produits', coalesce((
      select jsonb_agg(jsonb_build_object('id', p.id, 'nom', p.nom) order by p.nom)
      from public.defi_quotidien_produits dp join public.produits p on p.id = dp.produit_id
      where dp.quotidien_id = q.id), '[]'::jsonb),
    -- Bonus versés depuis le début, tous jours confondus.
    'bonus_verses_cfa', coalesce((
      select sum(g.bonus_cfa) from public.defi_gains g join public.defis d on d.id = g.defi_id
      where d.quotidien_id = q.id and g.statut = 'gagne'), 0)
  );
$fn$;

-- ---------------------------------------------------------------------------
-- 092 : une commande crée d'abord les défis du jour, puis les évalue.
-- ---------------------------------------------------------------------------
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
  perform public.defis_generer(c.restaurant_id);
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

-- ---------------------------------------------------------------------------
-- 092 : mes_defis crée d'abord les défis du jour (corps sinon inchangé).
-- ---------------------------------------------------------------------------
create or replace function public.mes_defis()
returns jsonb
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  v       public.utilisateurs%rowtype;
  v_debut timestamptz := date_trunc('day', now() at time zone 'Africa/Lome') at time zone 'Africa/Lome';
  v_fin   timestamptz := v_debut + interval '1 day';
begin
  v := public.exiger_employe(array['serveuse', 'manager', 'admin', 'brochettier']);
  perform public.defis_generer(v.restaurant_id);

  return jsonb_build_object(
    'maintenant', now(),
    'eligible', v.role::text = 'serveuse',
    'defis', coalesce((
      select jsonb_agg(x.j order by x.debut, x.fin, x.id)
      from (
        select d.debut, d.fin, d.id,
               public.defi_json(d) || jsonb_build_object(
                 'vendus', public.defi_vendus(d.id, v.id),
                 'gagne', exists (select 1 from public.defi_gains g where g.defi_id = d.id
                                    and g.utilisateur_id = v.id and g.seuil = d.quantite and g.statut = 'gagne'),
                 'paliers_gagnes', coalesce((
                   select jsonb_agg(g.seuil order by g.seuil) from public.defi_gains g
                   where g.defi_id = d.id and g.utilisateur_id = v.id and g.statut = 'gagne'), '[]'::jsonb),
                 'bonus_gagne_cfa', coalesce((
                   select sum(g.bonus_cfa) from public.defi_gains g
                   where g.defi_id = d.id and g.utilisateur_id = v.id and g.statut = 'gagne'), 0),
                 'vu', not exists (select 1 from public.defi_gains g where g.defi_id = d.id
                                     and g.utilisateur_id = v.id and g.statut = 'gagne' and g.vu_le is null),
                 'a_collecter_cfa', coalesce((
                   select sum(g.bonus_cfa) from public.defi_gains g
                   where g.defi_id = d.id and g.utilisateur_id = v.id and g.statut = 'gagne' and g.vu_le is null), 0),
                 'a_collecter_seuil', (
                   select max(g.seuil) from public.defi_gains g
                   where g.defi_id = d.id and g.utilisateur_id = v.id and g.statut = 'gagne' and g.vu_le is null),
                 'gagnante', (
                   select coalesce(nullif(trim(u.prenom), ''), u.nom)
                   from public.defi_gains x join public.utilisateurs u on u.id = x.utilisateur_id
                   where d.mode = 'premiere' and x.defi_id = d.id and x.seuil = d.quantite
                     and x.statut = 'gagne' and x.utilisateur_id <> v.id
                   limit 1),
                 'classement', case when d.utilisateur_id is null then coalesce((
                   select jsonb_agg(jsonb_build_object('nom', c.nom, 'vendus', c.vendus, 'moi', c.moi)
                                    order by c.vendus desc, c.moi desc, c.nom)
                   from (
                     select coalesce(nullif(trim(u.prenom), ''), u.nom) as nom,
                            public.defi_vendus(d.id, u.id) as vendus,
                            u.id = v.id as moi
                     from public.utilisateurs u
                     where u.restaurant_id = d.restaurant_id and u.role::text = 'serveuse'
                       and coalesce(u.actif, true)
                   ) c), '[]'::jsonb) else '[]'::jsonb end
               ) as j
        from public.defis d
        where d.restaurant_id = v.restaurant_id
          and d.debut < v_fin and d.fin > v_debut
          and (d.utilisateur_id is null or d.utilisateur_id = v.id)
          and (d.actif or exists (select 1 from public.defi_gains g where g.defi_id = d.id
                                    and g.utilisateur_id = v.id and g.statut = 'gagne'))
      ) x), '[]'::jsonb),
    'bonus_jour_cfa', coalesce((
      select sum(g.bonus_cfa) from public.defi_gains g join public.defis d on d.id = g.defi_id
      where g.utilisateur_id = v.id and g.statut = 'gagne'
        and d.debut < v_fin and d.fin > v_debut), 0)::int
  );
end;
$fn$;

-- ---------------------------------------------------------------------------
-- 092 : defis_equipe crée d'abord les défis du jour et liste en plus les
-- défis permanents (actifs et en pause).
-- ---------------------------------------------------------------------------
create or replace function public.defis_equipe(p_jour date default null, p_restaurant_id uuid default null)
returns jsonb
language plpgsql volatile security definer set search_path = public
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
  perform public.defis_generer(v_rest_id);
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
                          'gagne', exists (select 1 from public.defi_gains g where g.defi_id = d.id
                                             and g.utilisateur_id = u.id and g.seuil = d.quantite and g.statut = 'gagne'),
                          'bonus_cfa', coalesce((select sum(g.bonus_cfa) from public.defi_gains g
                                                 where g.defi_id = d.id and g.utilisateur_id = u.id and g.statut = 'gagne'), 0))
                        order by public.defi_vendus(d.id, u.id) desc, u.nom)
                 from public.utilisateurs u
                 where u.restaurant_id = d.restaurant_id and u.role::text = 'serveuse'
                   and (coalesce(u.actif, true) or exists (select 1 from public.defi_gains g
                                                           where g.defi_id = d.id and g.utilisateur_id = u.id))
                   and (d.utilisateur_id is null or d.utilisateur_id = u.id)), '[]'::jsonb),
               'bonus_verses_cfa', coalesce((
                 select sum(g.bonus_cfa) from public.defi_gains g
                 where g.defi_id = d.id and g.statut = 'gagne'), 0)
             ) order by d.debut, d.fin, d.id)
      from public.defis d
      where d.restaurant_id = v_rest_id and d.debut < v_fin and d.fin > v_debut), '[]'::jsonb),
    'quotidiens', coalesce((
      select jsonb_agg(public.defi_quotidien_json(q) order by q.en_pause, q.heure_debut, q.cree_le)
      from public.defis_quotidiens q where q.restaurant_id = v_rest_id), '[]'::jsonb),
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

-- ---------------------------------------------------------------------------
-- 092 : creer_defi accepte p_chaque_jour. Oui : défi permanent, qui commence
-- aujourd'hui si le créneau du jour n'est pas fini (sinon demain), ou au jour
-- choisi s'il est dans le futur.
-- ---------------------------------------------------------------------------
drop function if exists public.creer_defi(uuid[], integer, date, text, text, integer, text, uuid, text, uuid, jsonb);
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
  p_restaurant_id  uuid default null,
  p_paliers        jsonb default '[]'::jsonb,
  p_chaque_jour    boolean default false)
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
  v_paliers jsonb;
  v_nb_ok   boolean;
  v_aujourdhui date := (now() at time zone 'Africa/Lome')::date;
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

  if jsonb_typeof(coalesce(p_paliers, '[]'::jsonb)) <> 'array' or jsonb_array_length(coalesce(p_paliers, '[]'::jsonb)) > 3 then
    raise exception 'Trois paliers au plus';
  end if;
  if exists (
       select 1 from jsonb_array_elements(coalesce(p_paliers, '[]'::jsonb)) p
       where jsonb_typeof(p->'quantite') <> 'number' or jsonb_typeof(p->'bonus_cfa') <> 'number'
          or (p->>'quantite')::numeric <> trunc((p->>'quantite')::numeric)
          or (p->>'quantite')::int not between 1 and p_quantite - 1
          or (p->>'bonus_cfa')::numeric not between 0 and 100000) then
    raise exception 'Palier invalide : quantité entre 1 et %, bonus entre 0 et 100 000 FCFA', p_quantite - 1;
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('quantite', q, 'bonus_cfa', b) order by q), '[]'::jsonb), count(distinct q) = count(*)
    into v_paliers, v_nb_ok
  from (select (p->>'quantite')::int q, round((p->>'bonus_cfa')::numeric)::int b
        from jsonb_array_elements(coalesce(p_paliers, '[]'::jsonb)) p) x;
  if not v_nb_ok then
    raise exception 'Deux paliers ont la même quantité';
  end if;

  if p_heure_debut = p_heure_fin then
    raise exception 'Le début et la fin sont à la même heure';
  end if;
  v_debut := (coalesce(p_jour, v_aujourdhui) + p_heure_debut::time) at time zone 'Africa/Lome';
  v_fin := (coalesce(p_jour, v_aujourdhui) + p_heure_fin::time) at time zone 'Africa/Lome';
  if v_fin <= v_debut then
    v_fin := v_fin + interval '1 day';
  end if;
  if v_fin <= now() and not coalesce(p_chaque_jour, false) then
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

  if coalesce(p_chaque_jour, false) then
    insert into public.defis_quotidiens (restaurant_id, titre, quantite, heure_debut, heure_fin, bonus_cfa, mode,
                                         paliers, utilisateur_id, actif_depuis, cree_par_id, modifie_par_id)
    values (v_rest_id, left(trim(coalesce(p_titre, '')), 80), p_quantite, p_heure_debut::time, p_heure_fin::time,
            p_bonus_cfa, coalesce(p_mode, 'chacune'), v_paliers, p_utilisateur_id,
            greatest(now(), coalesce(p_jour, v_aujourdhui)::timestamp at time zone 'Africa/Lome'), v.id, v.id)
    returning id into v_id;
    insert into public.defi_quotidien_produits (quotidien_id, produit_id)
    select distinct v_id, x from unnest(p_produit_ids) x;
    perform public.defis_generer(v_rest_id);
    return public.defi_quotidien_json((select q from public.defis_quotidiens q where q.id = v_id));
  end if;

  insert into public.defis (restaurant_id, titre, quantite, debut, fin, bonus_cfa, mode, paliers, utilisateur_id, cree_par_id)
  values (v_rest_id, left(trim(coalesce(p_titre, '')), 80), p_quantite, v_debut, v_fin, p_bonus_cfa,
          coalesce(p_mode, 'chacune'), v_paliers, p_utilisateur_id, v.id)
  returning id into v_id;

  insert into public.defi_produits (defi_id, produit_id)
  select distinct v_id, x from unnest(p_produit_ids) x;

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

-- ---------------------------------------------------------------------------
-- Pause, reprise ou suppression d'un défi permanent (gérant ou admin).
--   pause     : le défi du jour s'arrête, plus aucun n'est créé ;
--   reprendre : le défi du jour revient s'il n'est pas fini ;
--   supprimer : comme une pause, puis le défi permanent disparaît (les défis
--               des jours passés et leurs bonus restent).
-- ---------------------------------------------------------------------------
create or replace function public.gerer_defi_quotidien(p_id uuid, p_action text, p_restaurant_id uuid default null)
returns jsonb
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  v         public.utilisateurs%rowtype;
  v_rest_id uuid;
  q         public.defis_quotidiens%rowtype;
  d         record;
  s         record;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  v_rest_id := public.defis_restaurant(v, p_restaurant_id);
  select * into q from public.defis_quotidiens where id = p_id and restaurant_id = v_rest_id for update;
  if not found then
    raise exception 'Défi introuvable';
  end if;

  if p_action = 'pause' then
    update public.defis_quotidiens set en_pause = true, modifie_par_id = v.id, modifie_le = now() where id = q.id;
    perform public.defis_quotidien_arreter_jour(q.id);
  elsif p_action = 'reprendre' then
    update public.defis_quotidiens
       set en_pause = false, actif_depuis = now(), modifie_par_id = v.id, modifie_le = now()
     where id = q.id;
    -- Défi du jour arrêté par la pause et pas encore fini : il reprend.
    for d in
      update public.defis set actif = true
       where quotidien_id = q.id and not actif and fin > now()
      returning id
    loop
      for s in
        select u.id from public.utilisateurs u
        where u.restaurant_id = q.restaurant_id and u.role::text = 'serveuse'
          and (q.utilisateur_id is null or u.id = q.utilisateur_id)
      loop
        perform public.defi_evaluer(d.id, s.id);
      end loop;
    end loop;
    perform public.defis_generer(v_rest_id);
  elsif p_action = 'supprimer' then
    perform public.defis_quotidien_arreter_jour(q.id);
    delete from public.defis_quotidiens where id = q.id;
    return jsonb_build_object('id', q.id, 'supprime', true);
  else
    raise exception 'Action inconnue';
  end if;

  return public.defi_quotidien_json((select x from public.defis_quotidiens x where x.id = q.id));
end;
$fn$;

-- Arrêter un défi du jour issu d'un défi permanent met le défi permanent en
-- pause (sinon il reviendrait tout seul).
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
  if d.quotidien_id is not null then
    update public.defis_quotidiens set en_pause = true, modifie_par_id = v.id, modifie_le = now()
     where id = d.quotidien_id and not en_pause;
  end if;
  if d.debut > now() and not exists (select 1 from public.defi_gains g where g.defi_id = d.id) then
    delete from public.defis where id = d.id;
  else
    update public.defis set actif = false where id = d.id;
  end if;
end;
$fn$;

revoke execute on function public.defi_quotidien_fenetre(public.defis_quotidiens, date) from public, anon, authenticated;
revoke execute on function public.defis_generer(uuid) from public, anon, authenticated;
revoke execute on function public.defis_quotidien_arreter_jour(uuid) from public, anon, authenticated;
revoke execute on function public.defi_quotidien_json(public.defis_quotidiens) from public, anon, authenticated;
revoke execute on function public.defi_json(public.defis) from public, anon, authenticated;
revoke execute on function public.defis_synchroniser_commande(uuid) from public, anon, authenticated;
revoke execute on function public.mes_defis() from public, anon;
revoke execute on function public.defis_equipe(date, uuid) from public, anon;
revoke execute on function public.creer_defi(uuid[], integer, date, text, text, integer, text, uuid, text, uuid, jsonb, boolean) from public, anon;
revoke execute on function public.gerer_defi_quotidien(uuid, text, uuid) from public, anon;
revoke execute on function public.arreter_defi(uuid, uuid) from public, anon;
grant execute on function public.mes_defis() to authenticated;
grant execute on function public.defis_equipe(date, uuid) to authenticated;
grant execute on function public.creer_defi(uuid[], integer, date, text, text, integer, text, uuid, text, uuid, jsonb, boolean) to authenticated;
grant execute on function public.gerer_defi_quotidien(uuid, text, uuid) to authenticated;
grant execute on function public.arreter_defi(uuid, uuid) to authenticated;

commit;

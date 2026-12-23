-- 092 - Défis à bonus pour les serveuses (« chemin des défis »)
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
-- Paliers (facultatifs, 3 au plus) : petits gains en chemin, par exemple
-- 200 F à 3 ventes, 300 F à 6, puis le bonus du défi à 10. Chaque palier se
-- gagne et se retire comme l'objectif final. En mode « premiere », seul
-- l'objectif final est réservé à la première ; les paliers restent ouverts
-- à toutes.
--
-- Course : chaque serveuse voit où en sont les autres sur les défis ouverts
-- à toute l'équipe (prénom et nombre vendu).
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
  -- Paliers intermédiaires : [{"quantite": 3, "bonus_cfa": 200}, ...], triés.
  paliers        jsonb not null default '[]'::jsonb check (jsonb_typeof(paliers) = 'array'),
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

-- Un gain par serveuse et par palier (seuil = quantité du palier ; l'objectif
-- final a seuil = defis.quantite).
create table if not exists public.defi_gains (
  defi_id        uuid not null references public.defis(id) on delete cascade,
  utilisateur_id uuid not null references public.utilisateurs(id) on delete cascade,
  seuil          integer not null,
  restaurant_id  uuid not null references public.restaurants(id) on delete cascade,
  statut         text not null check (statut in ('gagne', 'retire')),
  bonus_cfa      integer not null,
  gagne_le       timestamptz not null default now(),
  vu_le          timestamptz,
  modifie_le     timestamptz not null default now(),
  primary key (defi_id, utilisateur_id, seuil)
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

-- Tous les paliers d'un défi, objectif final compris (dernier).
create or replace function public.defi_paliers(d public.defis)
returns table (seuil integer, bonus_cfa integer, final boolean)
language sql stable security definer set search_path = public
as $fn$
  select x.seuil, x.bonus_cfa, x.final from (
    select (p->>'quantite')::int as seuil, (p->>'bonus_cfa')::int as bonus_cfa, false as final
    from jsonb_array_elements(d.paliers) p
    where (p->>'quantite')::int < d.quantite
    union all
    select d.quantite, d.bonus_cfa, true
  ) x order by x.seuil;
$fn$;

-- ---------------------------------------------------------------------------
-- Évalue un défi pour une serveuse : crédite ou retire chaque palier.
-- ---------------------------------------------------------------------------
create or replace function public.defi_evaluer(p_defi_id uuid, p_utilisateur_id uuid)
returns void
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  d        public.defis%rowtype;
  g        public.defi_gains%rowtype;
  pa       record;
  v_vendus int;
  v_trouve boolean;
  v_quoi   text;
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

  for pa in select * from public.defi_paliers(d) loop
    select * into g from public.defi_gains
     where defi_id = d.id and utilisateur_id = p_utilisateur_id and seuil = pa.seuil for update;
    v_trouve := found;
    v_quoi := case when pa.final then '' else ' (palier ' || pa.seuil || '/' || d.quantite || ')' end;

    if v_vendus >= pa.seuil and (not v_trouve or g.statut = 'retire') then
      if pa.final and d.mode = 'premiere' and exists (
           select 1 from public.defi_gains x
           where x.defi_id = d.id and x.seuil = pa.seuil and x.statut = 'gagne'
             and x.utilisateur_id <> p_utilisateur_id) then
        continue;
      end if;
      insert into public.defi_gains (defi_id, utilisateur_id, seuil, restaurant_id, statut, bonus_cfa, gagne_le, vu_le, modifie_le)
      values (d.id, p_utilisateur_id, pa.seuil, d.restaurant_id, 'gagne', pa.bonus_cfa, now(), null, now())
      on conflict (defi_id, utilisateur_id, seuil) do update
        set statut = 'gagne', bonus_cfa = excluded.bonus_cfa, gagne_le = now(), vu_le = null, modifie_le = now();
      if pa.bonus_cfa > 0 then
        insert into public.pourboire_transactions
          (utilisateur_id, restaurant_id, type, montant_cfa, description)
        values (p_utilisateur_id, d.restaurant_id, 'ajustement', pa.bonus_cfa,
                'Bonus défi' || v_quoi || ' : ' || public.defi_libelle(d.id));
      end if;
    elsif v_vendus < pa.seuil and v_trouve and g.statut = 'gagne' then
      update public.defi_gains set statut = 'retire', modifie_le = now()
       where defi_id = d.id and utilisateur_id = p_utilisateur_id and seuil = pa.seuil;
      if g.bonus_cfa > 0 then
        insert into public.pourboire_transactions
          (utilisateur_id, restaurant_id, type, montant_cfa, description)
        values (p_utilisateur_id, d.restaurant_id, 'ajustement', -g.bonus_cfa,
                'Bonus défi' || v_quoi || ' retiré (commande annulée) : ' || public.defi_libelle(d.id));
      end if;
    end if;
  end loop;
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
    'paliers', coalesce((
      select jsonb_agg(jsonb_build_object('quantite', p.seuil, 'bonus_cfa', p.bonus_cfa) order by p.seuil)
      from public.defi_paliers(d) p where not p.final), '[]'::jsonb),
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
                 'gagne', exists (select 1 from public.defi_gains g where g.defi_id = d.id
                                    and g.utilisateur_id = v.id and g.seuil = d.quantite and g.statut = 'gagne'),
                 'paliers_gagnes', coalesce((
                   select jsonb_agg(g.seuil order by g.seuil) from public.defi_gains g
                   where g.defi_id = d.id and g.utilisateur_id = v.id and g.statut = 'gagne'), '[]'::jsonb),
                 'bonus_gagne_cfa', coalesce((
                   select sum(g.bonus_cfa) from public.defi_gains g
                   where g.defi_id = d.id and g.utilisateur_id = v.id and g.statut = 'gagne'), 0),
                 -- Gains pas encore « collectés » (coffre à ouvrir).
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
                 -- Course : défis ouverts à toute l'équipe, serveuses actives.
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
   where defi_id = p_defi_id and utilisateur_id = v.id and statut = 'gagne' and vu_le is null;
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
  p_restaurant_id  uuid default null,
  p_paliers        jsonb default '[]'::jsonb)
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

  -- Paliers : 3 au plus, quantités distinctes entre 1 et l'objectif - 1.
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

  insert into public.defis (restaurant_id, titre, quantite, debut, fin, bonus_cfa, mode, paliers, utilisateur_id, cree_par_id)
  values (v_rest_id, left(trim(coalesce(p_titre, '')), 80), p_quantite, v_debut, v_fin, p_bonus_cfa,
          coalesce(p_mode, 'chacune'), v_paliers, p_utilisateur_id, v.id)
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
revoke execute on function public.defi_paliers(public.defis) from public, anon, authenticated;
revoke execute on function public.trg_defis_commande() from public, anon, authenticated;
revoke execute on function public.trg_defis_ligne() from public, anon, authenticated;
revoke execute on function public.mes_defis() from public, anon;
revoke execute on function public.collecter_defi(uuid) from public, anon;
revoke execute on function public.defis_equipe(date, uuid) from public, anon;
revoke execute on function public.creer_defi(uuid[], integer, date, text, text, integer, text, uuid, text, uuid, jsonb) from public, anon;
revoke execute on function public.arreter_defi(uuid, uuid) from public, anon;
grant execute on function public.mes_defis() to authenticated;
grant execute on function public.collecter_defi(uuid) to authenticated;
grant execute on function public.defis_equipe(date, uuid) to authenticated;
grant execute on function public.creer_defi(uuid[], integer, date, text, text, integer, text, uuid, text, uuid, jsonb) to authenticated;
grant execute on function public.arreter_defi(uuid, uuid) to authenticated;

commit;

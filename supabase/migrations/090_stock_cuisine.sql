-- 090 - Contrôle des stocks cuisine (pains, viande, mayonnaise, chou...)
-- ---------------------------------------------------------------------------
-- Le gérant / l'admin déclarent les ingrédients à surveiller et, pour chacun,
-- les plats qui les utilisent (ex. « Pain shawarma » : 1 par SHAWARMA,
-- 1 par SHAWARMA POULET...). Aux heures de contrôle (par défaut 19:00, 20:00,
-- 21:00, 22:00 et 22:30, heure de Lomé), l'application cuisine sonne et demande
-- combien il en reste. On compare avec les ventes habituelles : ce qui a été
-- vendu de l'heure actuelle à la fin du service, les 4 derniers mêmes jours de
-- la semaine (moyenne et soirée la plus forte).
-- Rappel aussi selon les commandes qui arrivent : après N portions vendues
-- depuis le dernier relevé, et quand le reste estimé passe sous le seuil bas.
--
-- Deux façons de compter, au choix par ingrédient :
--   quantite : la cuisine donne le nombre restant (pains, portions) ;
--   niveau   : la cuisine choisit Très suffisant / Suffisant / Pas assez
--              (ex. la viande, utilisée dans presque tous les plats).
--              « Pas assez » alerte le gérant et l'admin.
--
-- Nouvelles tables (RLS activé, sans politique : accès uniquement par les
-- fonctions ci-dessous). Aucune table existante n'est modifiée. Relançable.
-- ---------------------------------------------------------------------------

begin;

create table if not exists public.stock_ingredients (
  id            uuid primary key default gen_random_uuid(),
  restaurant_id uuid not null references public.restaurants(id) on delete cascade,
  nom           text not null check (length(trim(nom)) between 1 and 60),
  unite         text not null default 'portions' check (length(trim(unite)) between 1 and 30),
  mode          text not null default 'quantite' check (mode in ('quantite', 'niveau')),
  actif         boolean not null default true,
  cree_le       timestamptz not null default now(),
  unique (restaurant_id, nom)
);

create table if not exists public.stock_ingredient_produits (
  ingredient_id uuid not null references public.stock_ingredients(id) on delete cascade,
  produit_id    uuid not null references public.produits(id) on delete cascade,
  portions      numeric(6, 2) not null default 1 check (portions > 0),
  primary key (ingredient_id, produit_id)
);
create index if not exists stock_ingredient_produits_produit_idx
  on public.stock_ingredient_produits (produit_id);

create table if not exists public.stock_controles (
  id                 uuid primary key default gen_random_uuid(),
  restaurant_id      uuid not null references public.restaurants(id) on delete cascade,
  ingredient_id      uuid not null references public.stock_ingredients(id) on delete cascade,
  portions_restantes integer check (portions_restantes between 0 and 100000),
  niveau             text check (niveau in ('tres_suffisant', 'suffisant', 'pas_assez')),
  declare_par        uuid references public.utilisateurs(id) on delete set null,
  declare_le         timestamptz not null default now(),
  check (portions_restantes is not null or niveau is not null)
);
create index if not exists stock_controles_ingredient_idx
  on public.stock_controles (ingredient_id, declare_le desc);

create table if not exists public.stock_parametres (
  restaurant_id        uuid primary key references public.restaurants(id) on delete cascade,
  heures_controle      text[] not null default array['19:00', '20:00', '21:00', '22:00', '22:30'],
  rappel_apres_portions integer not null default 15 check (rappel_apres_portions between 0 and 1000),
  seuil_bas            integer not null default 5 check (seuil_bas between 0 and 1000),
  fin_service          text not null default '23:59',
  modifie_le           timestamptz not null default now()
);

alter table public.stock_ingredients enable row level security;
alter table public.stock_ingredient_produits enable row level security;
alter table public.stock_controles enable row level security;
alter table public.stock_parametres enable row level security;

-- ---------------------------------------------------------------------------
-- Établissement visé : le sien, ou un établissement autorisé, ou tout (admin).
-- Même règle que ventes_semaine (089).
-- ---------------------------------------------------------------------------
create or replace function public.stock_cuisine_restaurant(v public.utilisateurs, p_restaurant_id uuid)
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

-- "HH:MM" -> time, null si invalide.
create or replace function public.stock_cuisine_heure(p text)
returns time
language plpgsql immutable
as $fn$
begin
  if p is null or p !~ '^([01]?[0-9]|2[0-3]):[0-5][0-9]$' then
    return null;
  end if;
  return p::time;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- État du soir : dernier relevé, consommé depuis, reste estimé, besoin
-- habituel jusqu'à la fin du service, verdict et rappel à faire.
-- Cuisine : ingrédients de son poste. Gérant / admin : tous.
-- ---------------------------------------------------------------------------
create or replace function public.stock_cuisine_etat(p_restaurant_id uuid default null)
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v           public.utilisateurs%rowtype;
  v_rest_id   uuid;
  v_poste     text;
  v_par       public.stock_parametres%rowtype;
  v_now       timestamp := (now() at time zone 'Africa/Lome');
  v_jour      date := (now() at time zone 'Africa/Lome')::date;
  v_heure     time := (now() at time zone 'Africa/Lome')::time;
  v_fin       time;
  v_premier   time;
  v_creneau   time;
  v_prochain  time;
  v_ingr      jsonb;
begin
  v := public.exiger_employe(array['cuisinier', 'brochettier', 'manager', 'admin']);
  v_rest_id := public.stock_cuisine_restaurant(v, p_restaurant_id);
  v_poste := public.poste_employe(v);

  select * into v_par from public.stock_parametres where restaurant_id = v_rest_id;
  if not found then
    v_par.heures_controle := array['19:00', '20:00', '21:00', '22:00', '22:30'];
    v_par.rappel_apres_portions := 15;
    v_par.seuil_bas := 5;
    v_par.fin_service := '23:59';
  end if;
  v_fin := coalesce(public.stock_cuisine_heure(v_par.fin_service), '23:59'::time);

  select min(h), max(h) filter (where h <= v_heure), min(h) filter (where h > v_heure)
  into v_premier, v_creneau, v_prochain
  from (select public.stock_cuisine_heure(x) as h from unnest(v_par.heures_controle) x) t
  where h is not null;

  with ingr as (
    select i.*
    from public.stock_ingredients i
    where i.restaurant_id = v_rest_id and i.actif
      and (v_poste is null or exists (
        select 1 from public.stock_ingredient_produits ip
        join public.produits p on p.id = ip.produit_id
        join public.me_activites a on a.id = p.activite_id
        where ip.ingredient_id = i.id and a.poste_preparation = v_poste))
  ),
  dernier as (
    select distinct on (sc.ingredient_id)
           sc.ingredient_id, sc.portions_restantes, sc.niveau, sc.declare_le, u.nom as par
    from public.stock_controles sc
    left join public.utilisateurs u on u.id = sc.declare_par
    where sc.ingredient_id in (select id from ingr)
      and (sc.declare_le at time zone 'Africa/Lome')::date = v_jour
    order by sc.ingredient_id, sc.declare_le desc
  ),
  conso as (
    select d.ingredient_id, coalesce(sum(lc.quantite * ip.portions), 0) as portions
    from dernier d
    join public.stock_ingredient_produits ip on ip.ingredient_id = d.ingredient_id
    join public.lignes_commande lc on lc.produit_id = ip.produit_id
    join public.commandes c on c.id = lc.commande_id
    where c.restaurant_id = v_rest_id and c.statut <> 'annulee'
      and c.created_at > d.declare_le
    group by d.ingredient_id
  ),
  -- Ventes des 4 derniers mêmes jours, de l'heure actuelle à la fin du service.
  jours as (
    select (v_jour - 7 * k) as jour from generate_series(1, 4) k
  ),
  jours_ouverts as (
    select j.jour from jours j
    where exists (
      select 1 from public.commandes c
      where c.restaurant_id = v_rest_id and c.statut <> 'annulee'
        and c.created_at >= (j.jour::timestamp at time zone 'Africa/Lome')
        and c.created_at <  ((j.jour + 1)::timestamp at time zone 'Africa/Lome'))
  ),
  hist as (
    select i.id as ingredient_id, jo.jour,
           coalesce((
             select sum(lc.quantite * ip.portions)
             from public.stock_ingredient_produits ip
             join public.lignes_commande lc on lc.produit_id = ip.produit_id
             join public.commandes c on c.id = lc.commande_id
             where ip.ingredient_id = i.id
               and c.restaurant_id = v_rest_id and c.statut <> 'annulee'
               and c.created_at >= ((jo.jour + v_heure)::timestamp at time zone 'Africa/Lome')
               and c.created_at <  ((jo.jour + v_fin)::timestamp at time zone 'Africa/Lome')
           ), 0) as portions
    from ingr i cross join jours_ouverts jo
    where v_heure < v_fin
  ),
  besoin as (
    select ingredient_id, ceil(avg(portions))::int as moyen, ceil(max(portions))::int as max, count(*)::int as nb_jours
    from hist group by ingredient_id
  ),
  calc as (
    select i.id, i.nom, i.unite, i.mode,
           d.portions_restantes, d.niveau, d.declare_le, d.par,
           coalesce(ceil(co.portions), 0)::int as consomme,
           case when d.ingredient_id is null or i.mode = 'niveau' then null
                else greatest(0, d.portions_restantes - coalesce(ceil(co.portions), 0)::int) end as estime,
           coalesce(b.moyen, 0) as besoin_moyen,
           coalesce(b.max, 0) as besoin_max,
           coalesce(b.nb_jours, 0) as nb_jours,
           (select coalesce(jsonb_agg(p.nom order by p.nom), '[]'::jsonb)
              from public.stock_ingredient_produits ip join public.produits p on p.id = ip.produit_id
              where ip.ingredient_id = i.id) as produits
    from ingr i
    left join dernier d on d.ingredient_id = i.id
    left join conso co on co.ingredient_id = i.id
    left join besoin b on b.ingredient_id = i.id
  ),
  verdict as (
    select c.*,
      case
        when c.mode = 'niveau' then case c.niveau
          when 'tres_suffisant' then 'ok' when 'suffisant' then 'juste' when 'pas_assez' then 'manque'
          else 'inconnu' end
        when c.estime is null then 'inconnu'
        when c.estime >= c.besoin_max then 'ok'
        when c.estime >= c.besoin_moyen then 'juste'
        else 'manque'
      end as statut,
      case
        -- Hors des heures de contrôle : pas de rappel.
        when v_premier is null or v_heure < v_premier or v_heure >= v_fin then null
        -- Heure de contrôle passée sans relevé depuis.
        when v_creneau is not null and (c.declare_le is null
              or c.declare_le < ((v_jour + v_creneau)::timestamp at time zone 'Africa/Lome'))
          then 'heure'
        -- Mode niveau : seulement aux heures de contrôle.
        when c.mode = 'niveau' then null
        -- Beaucoup de commandes depuis le dernier relevé.
        when v_par.rappel_apres_portions > 0 and c.consomme >= v_par.rappel_apres_portions
          then 'commandes'
        -- Le reste estimé vient de passer sous le seuil bas.
        when c.estime is not null and c.estime <= v_par.seuil_bas
              and c.portions_restantes > v_par.seuil_bas
          then 'bas'
      end as raison
    from calc c
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', x.id,
           'nom', x.nom,
           'unite', x.unite,
           'mode', x.mode,
           'niveau', x.niveau,
           'produits', x.produits,
           'dernier_releve', x.portions_restantes,
           'releve_le', x.declare_le,
           'releve_par', x.par,
           'consomme_depuis', x.consomme,
           'reste_estime', x.estime,
           'besoin_moyen', x.besoin_moyen,
           'besoin_max', x.besoin_max,
           'jours_compares', x.nb_jours,
           'manque', case when x.estime is null then null else greatest(0, x.besoin_moyen - x.estime) end,
           'statut', x.statut,
           'raison', x.raison
         ) order by x.nom), '[]'::jsonb)
  into v_ingr
  from verdict x;

  return jsonb_build_object(
    'restaurant_id', v_rest_id,
    'maintenant', to_char(v_now, 'YYYY-MM-DD"T"HH24:MI:SS'),
    'creneau', to_char(v_creneau, 'HH24:MI'),
    'prochain_creneau', to_char(v_prochain, 'HH24:MI'),
    'fin_service', to_char(v_fin, 'HH24:MI'),
    'a_controler', exists (select 1 from jsonb_array_elements(v_ingr) e where e->>'raison' is not null),
    'ingredients', v_ingr
  );
end;
$fn$;

-- ---------------------------------------------------------------------------
-- Relevé de la cuisine : [{"ingredient_id": "...", "portions": 25},
--                         {"ingredient_id": "...", "niveau": "pas_assez"}, ...]
-- ---------------------------------------------------------------------------
create or replace function public.stock_cuisine_declarer(p_releves jsonb, p_restaurant_id uuid default null)
returns jsonb
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  v         public.utilisateurs%rowtype;
  v_rest_id uuid;
  r         jsonb;
  v_ingr    uuid;
  v_portions integer;
  v_niveau  text;
  v_mode    text;
begin
  v := public.exiger_employe(array['cuisinier', 'brochettier', 'manager', 'admin']);
  v_rest_id := public.stock_cuisine_restaurant(v, p_restaurant_id);
  if jsonb_typeof(p_releves) <> 'array' or jsonb_array_length(p_releves) = 0 then
    raise exception 'Aucun relevé';
  end if;

  for r in select * from jsonb_array_elements(p_releves) loop
    v_ingr := (r->>'ingredient_id')::uuid;
    select mode into v_mode from public.stock_ingredients
    where id = v_ingr and restaurant_id = v_rest_id;
    if not found then
      raise exception 'Ingrédient inconnu';
    end if;
    if v_mode = 'niveau' then
      v_niveau := r->>'niveau';
      v_portions := null;
      if v_niveau is null or v_niveau not in ('tres_suffisant', 'suffisant', 'pas_assez') then
        raise exception 'Niveau invalide';
      end if;
    else
      v_niveau := null;
      v_portions := (r->>'portions')::integer;
      if v_portions is null or v_portions < 0 or v_portions > 100000 then
        raise exception 'Quantité invalide';
      end if;
    end if;
    insert into public.stock_controles (restaurant_id, ingredient_id, portions_restantes, niveau, declare_par)
    values (v_rest_id, v_ingr, v_portions, v_niveau, v.id);
  end loop;

  return public.stock_cuisine_etat(v_rest_id);
end;
$fn$;

-- ---------------------------------------------------------------------------
-- Configuration (gérant / admin)
-- ---------------------------------------------------------------------------
create or replace function public.stock_cuisine_config(p_restaurant_id uuid default null)
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v         public.utilisateurs%rowtype;
  v_rest_id uuid;
  v_par     public.stock_parametres%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  v_rest_id := public.stock_cuisine_restaurant(v, p_restaurant_id);
  select * into v_par from public.stock_parametres where restaurant_id = v_rest_id;

  return jsonb_build_object(
    'restaurant_id', v_rest_id,
    'parametres', jsonb_build_object(
      'heures_controle', to_jsonb(coalesce(v_par.heures_controle, array['19:00', '20:00', '21:00', '22:00', '22:30'])),
      'rappel_apres_portions', coalesce(v_par.rappel_apres_portions, 15),
      'seuil_bas', coalesce(v_par.seuil_bas, 5),
      'fin_service', coalesce(v_par.fin_service, '23:59')
    ),
    'ingredients', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', i.id, 'nom', i.nom, 'unite', i.unite, 'mode', i.mode, 'actif', i.actif,
               'produits', (
                 select coalesce(jsonb_agg(jsonb_build_object(
                          'produit_id', ip.produit_id, 'nom', p.nom, 'portions', ip.portions)
                        order by p.nom), '[]'::jsonb)
                 from public.stock_ingredient_produits ip
                 join public.produits p on p.id = ip.produit_id
                 where ip.ingredient_id = i.id)
             ) order by i.nom), '[]'::jsonb)
      from public.stock_ingredients i where i.restaurant_id = v_rest_id
    ),
    'produits', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'id', p.id, 'nom', p.nom, 'activite', a.nom, 'poste', a.poste_preparation
             ) order by a.nom, p.nom), '[]'::jsonb)
      from public.produits p
      join public.me_activites a on a.id = p.activite_id
      where a.restaurant_id = v_rest_id and not coalesce(p.archive, false)
        and a.poste_preparation <> 'aucun'
    )
  );
end;
$fn$;

-- p_produits : [{"produit_id": "...", "portions": 1}, ...]. p_id null = création.
create or replace function public.stock_cuisine_enregistrer_ingredient(
  p_id uuid, p_nom text, p_unite text, p_actif boolean, p_produits jsonb,
  p_restaurant_id uuid default null, p_mode text default 'quantite')
returns uuid
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  v         public.utilisateurs%rowtype;
  v_rest_id uuid;
  v_id      uuid := p_id;
  v_mode    text := coalesce(p_mode, 'quantite');
begin
  v := public.exiger_employe(array['manager', 'admin']);
  v_rest_id := public.stock_cuisine_restaurant(v, p_restaurant_id);
  if v_mode not in ('quantite', 'niveau') then
    raise exception 'Mode invalide';
  end if;

  if v_id is null then
    insert into public.stock_ingredients (restaurant_id, nom, unite, mode, actif)
    values (v_rest_id, trim(p_nom), coalesce(nullif(trim(p_unite), ''), 'portions'), v_mode, coalesce(p_actif, true))
    returning id into v_id;
  else
    update public.stock_ingredients
    set nom = trim(p_nom), unite = coalesce(nullif(trim(p_unite), ''), 'portions'), mode = v_mode,
        actif = coalesce(p_actif, true)
    where id = v_id and restaurant_id = v_rest_id;
    if not found then
      raise exception 'Ingrédient inconnu';
    end if;
  end if;

  delete from public.stock_ingredient_produits where ingredient_id = v_id;
  insert into public.stock_ingredient_produits (ingredient_id, produit_id, portions)
  select v_id, (e->>'produit_id')::uuid, coalesce((e->>'portions')::numeric, 1)
  from jsonb_array_elements(coalesce(p_produits, '[]'::jsonb)) e
  join public.produits p on p.id = (e->>'produit_id')::uuid
  join public.me_activites a on a.id = p.activite_id and a.restaurant_id = v_rest_id
  on conflict do nothing;

  return v_id;
end;
$fn$;

create or replace function public.stock_cuisine_supprimer_ingredient(p_id uuid, p_restaurant_id uuid default null)
returns void
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  v         public.utilisateurs%rowtype;
  v_rest_id uuid;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  v_rest_id := public.stock_cuisine_restaurant(v, p_restaurant_id);
  delete from public.stock_ingredients where id = p_id and restaurant_id = v_rest_id;
end;
$fn$;

create or replace function public.stock_cuisine_enregistrer_parametres(
  p_heures text[], p_rappel_apres_portions integer, p_seuil_bas integer, p_fin_service text,
  p_restaurant_id uuid default null)
returns void
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  v         public.utilisateurs%rowtype;
  v_rest_id uuid;
  v_heures  text[];
begin
  v := public.exiger_employe(array['manager', 'admin']);
  v_rest_id := public.stock_cuisine_restaurant(v, p_restaurant_id);

  select coalesce(array_agg(to_char(h, 'HH24:MI') order by h), array[]::text[]) into v_heures
  from (select distinct public.stock_cuisine_heure(trim(x)) as h from unnest(coalesce(p_heures, array[]::text[])) x) t
  where h is not null;
  if public.stock_cuisine_heure(trim(p_fin_service)) is null then
    raise exception 'Heure de fin de service invalide';
  end if;

  insert into public.stock_parametres as sp
    (restaurant_id, heures_controle, rappel_apres_portions, seuil_bas, fin_service, modifie_le)
  values (v_rest_id, v_heures, greatest(0, coalesce(p_rappel_apres_portions, 0)),
          greatest(0, coalesce(p_seuil_bas, 0)), to_char(public.stock_cuisine_heure(trim(p_fin_service)), 'HH24:MI'), now())
  on conflict (restaurant_id) do update
    set heures_controle = excluded.heures_controle,
        rappel_apres_portions = excluded.rappel_apres_portions,
        seuil_bas = excluded.seuil_bas,
        fin_service = excluded.fin_service,
        modifie_le = now();
end;
$fn$;

revoke execute on function public.stock_cuisine_restaurant(public.utilisateurs, uuid) from public, anon, authenticated;
revoke execute on function public.stock_cuisine_etat(uuid) from public, anon;
revoke execute on function public.stock_cuisine_declarer(jsonb, uuid) from public, anon;
revoke execute on function public.stock_cuisine_config(uuid) from public, anon;
revoke execute on function public.stock_cuisine_enregistrer_ingredient(uuid, text, text, boolean, jsonb, uuid, text) from public, anon;
revoke execute on function public.stock_cuisine_supprimer_ingredient(uuid, uuid) from public, anon;
revoke execute on function public.stock_cuisine_enregistrer_parametres(text[], integer, integer, text, uuid) from public, anon;
grant execute on function public.stock_cuisine_etat(uuid) to authenticated;
grant execute on function public.stock_cuisine_declarer(jsonb, uuid) to authenticated;
grant execute on function public.stock_cuisine_config(uuid) to authenticated;
grant execute on function public.stock_cuisine_enregistrer_ingredient(uuid, text, text, boolean, jsonb, uuid, text) to authenticated;
grant execute on function public.stock_cuisine_supprimer_ingredient(uuid, uuid) to authenticated;
grant execute on function public.stock_cuisine_enregistrer_parametres(text[], integer, integer, text, uuid) to authenticated;

commit;

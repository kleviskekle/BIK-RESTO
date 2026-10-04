-- 059 - Gestion dynamique des catégories (activités) par le manager
-- Prérequis : migrations 001 à 058. Relancable. Tout ou rien (transaction).
--
--   * me_activites.icone   : emoji affiché dans l'interface (ex. '🍔')
--   * me_activites.couleur : couleur d'accent hex (ex. '#FF5722')
--   * enregistrer_activite : création / modification par le manager
--   * supprimer_activite   : suppression (refusée si des produits y sont rattachés)
--   * catalogue_manager()  : inclut icone + couleur dans le bloc activité

begin;

-- ── 1. Colonnes icone et couleur ──────────────────────────────────────────────

alter table public.me_activites
  add column if not exists icone   text not null default '🍽️',
  add column if not exists couleur text not null default '#607D8B';

-- Backfill des catégories existantes avec des icônes / couleurs cohérentes
update public.me_activites set icone = '🍔', couleur = '#FF5722'
where lower(nom) like 'fast%' and icone = '🍽️';

update public.me_activites set icone = '🍹', couleur = '#2196F3'
where lower(nom) like 'bar%' and icone = '🍽️';

update public.me_activites set icone = '🍦', couleur = '#00BCD4'
where lower(nom) like 'glac%' and icone = '🍽️';

update public.me_activites set icone = '🔥', couleur = '#FF9800'
where lower(nom) like 'broch%' and icone = '🍽️';

update public.me_activites set icone = '🛒', couleur = '#4CAF50'
where lower(nom) like 'mini%' and icone = '🍽️';

-- ── 2. catalogue_manager : inclut icone + couleur ────────────────────────────

create or replace function public.catalogue_manager()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v        public.utilisateurs%rowtype;
  v_resultat jsonb;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  select coalesce(jsonb_agg(jsonb_build_object(
           'id',              a.id,
           'nom',             a.nom,
           'poste',           a.poste_preparation,
           'visible_service', a.visible_service,
           'icone',           a.icone,
           'couleur',         a.couleur,
           'articles', coalesce((
             select jsonb_agg(jsonb_build_object(
                      'id',          p.id,
                      'nom',         p.nom,
                      'prix',        round(p.prix_vente_cfa)::bigint,
                      'prix_achat',  coalesce(p.prix_achat, 0),
                      'en_vente',    coalesce(p.en_vente, true),
                      'suivi_stock', coalesce(p.suivi_stock, false),
                      'stock',       coalesce(p.stock_actuel, 0),
                      'image_url',   p.image_url,
                      'code_barre',  p.code_barre
                    ) order by p.nom)
             from public.produits p
             where p.activite_id = a.id
             and not p.archive
           ), '[]'::jsonb)
         ) order by a.nom), '[]'::jsonb)
  into v_resultat
  from public.me_activites a
  where a.restaurant_id = v.restaurant_id;

  return v_resultat;
end;
$fn$;

revoke execute on function public.catalogue_manager() from public, anon;
grant  execute on function public.catalogue_manager() to   authenticated;

-- ── 3. enregistrer_activite : création / modification ────────────────────────

create or replace function public.enregistrer_activite(
  p_id              uuid     default null,
  p_nom             text     default '',
  p_poste           text     default 'aucun',
  p_visible_service boolean  default true,
  p_icone           text     default '🍽️',
  p_couleur         text     default '#607D8B'
)
returns uuid
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v       public.utilisateurs%rowtype;
  v_nom   text := trim(coalesce(p_nom, ''));
  v_icone text := trim(coalesce(p_icone, '🍽️'));
  v_id    uuid;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  if char_length(v_nom) < 2 or char_length(v_nom) > 100 then
    raise exception 'NOM_INVALIDE';
  end if;
  if p_poste not in ('cuisine', 'bar', 'glacier', 'grill', 'aucun') then
    raise exception 'POSTE_INVALIDE';
  end if;
  if char_length(v_icone) = 0 then
    v_icone := '🍽️';
  end if;

  if p_id is null then
    if exists (
      select 1 from public.me_activites a
      where a.restaurant_id = v.restaurant_id
      and lower(a.nom) = lower(v_nom)
    ) then
      raise exception 'ACTIVITE_EXISTE';
    end if;
    insert into public.me_activites
      (restaurant_id, nom, poste_preparation, visible_service, icone, couleur)
    values
      (v.restaurant_id, v_nom, p_poste,
       coalesce(p_visible_service, true),
       v_icone,
       coalesce(nullif(trim(p_couleur), ''), '#607D8B'))
    returning id into v_id;
  else
    if exists (
      select 1 from public.me_activites a
      where a.restaurant_id = v.restaurant_id
      and lower(a.nom) = lower(v_nom)
      and a.id <> p_id
    ) then
      raise exception 'ACTIVITE_EXISTE';
    end if;
    update public.me_activites
    set nom               = v_nom,
        poste_preparation = p_poste,
        visible_service   = coalesce(p_visible_service, true),
        icone             = v_icone,
        couleur           = coalesce(nullif(trim(p_couleur), ''), couleur)
    where id = p_id
    and restaurant_id = v.restaurant_id
    returning id into v_id;
    if v_id is null then
      raise exception 'ACTIVITE_INTROUVABLE';
    end if;
  end if;

  return v_id;
end;
$fn$;

revoke execute on function public.enregistrer_activite(uuid, text, text, boolean, text, text)
  from public, anon;
grant  execute on function public.enregistrer_activite(uuid, text, text, boolean, text, text)
  to   authenticated;

-- ── 4. supprimer_activite : refuse si des produits actifs y sont rattachés ───

create or replace function public.supprimer_activite(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  if not exists (
    select 1 from public.me_activites a
    where a.id = p_id and a.restaurant_id = v.restaurant_id
  ) then
    raise exception 'ACTIVITE_INTROUVABLE';
  end if;

  if exists (
    select 1 from public.produits p
    where p.activite_id = p_id and not p.archive
  ) then
    raise exception 'ACTIVITE_NON_VIDE';
  end if;

  delete from public.me_activites
  where id = p_id and restaurant_id = v.restaurant_id;
end;
$fn$;

revoke execute on function public.supprimer_activite(uuid) from public, anon;
grant  execute on function public.supprimer_activite(uuid) to   authenticated;

commit;

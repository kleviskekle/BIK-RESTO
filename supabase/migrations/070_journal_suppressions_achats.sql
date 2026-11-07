-- 070 - Journal des suppressions d'achats
-- Chaque suppression d'achat est tracée avant la suppression effective.
-- Permet au manager de consulter l'historique complet de ce qui a été effacé.

-- -----------------------------------------------------------------------
-- 1. Table de journalisation
-- -----------------------------------------------------------------------
create table public.journal_suppressions_achats (
  id                 uuid        primary key default gen_random_uuid(),
  restaurant_id      uuid        not null references public.restaurants(id) on delete cascade,
  achat_id           uuid,                        -- id original (plus présent dans achats)
  nom                text        not null,         -- copie du nom catégorie au moment de la suppression
  emoji              text        not null,
  categorie_nom      text        not null,
  catalogue_nom      text,
  catalogue_emoji    text,
  montant            integer     not null,
  note               text,
  achete_le          timestamptz not null,
  supprime_le        timestamptz not null default now(),
  supprime_par_id    uuid,                        -- id utilisateur (peut être null si compte supprimé)
  supprime_par_nom   text        not null default 'Inconnu'
);

create index idx_journal_suppr_restaurant
  on public.journal_suppressions_achats (restaurant_id, supprime_le desc);

alter table public.journal_suppressions_achats enable row level security;

create policy bik_journal_suppressions_achats on public.journal_suppressions_achats
  for all to authenticated
  using  (restaurant_id = public.restaurant_courant())
  with check (restaurant_id = public.restaurant_courant());

-- -----------------------------------------------------------------------
-- 2. Modifier supprimer_achat : logguer avant de supprimer
-- -----------------------------------------------------------------------
create or replace function public.supprimer_achat(p_id uuid)
returns text language plpgsql security definer set search_path = public as $fn$
declare
  v_achat record;
  v_supprimeur text;
begin
  perform public.exiger_employe(array['manager', 'admin']);

  -- Récupérer les détails de l'achat avant suppression
  select
    a.id,
    a.restaurant_id,
    a.montant,
    a.note,
    a.achete_le,
    c.nom         as nom,
    c.emoji       as emoji,
    c.nom         as categorie_nom,
    ca.nom        as catalogue_nom,
    ca.emoji      as catalogue_emoji
  into v_achat
  from  public.achats a
  join  public.categories_achats c  on c.id = a.categorie_id
  left  join public.catalogues_achats ca on ca.id = c.catalogue_id
  where a.id = p_id
    and a.restaurant_id = public.restaurant_courant();

  if not found then
    raise exception 'ACHAT_INTROUVABLE';
  end if;

  -- Nom du manager qui supprime
  select u.nom into v_supprimeur
  from   public.utilisateurs u
  where  u.id = public.utilisateur_courant_id();

  -- Journaliser
  insert into public.journal_suppressions_achats
    (restaurant_id, achat_id, nom, emoji, categorie_nom,
     catalogue_nom, catalogue_emoji,
     montant, note, achete_le,
     supprime_par_id, supprime_par_nom)
  values
    (v_achat.restaurant_id, v_achat.id, v_achat.nom, v_achat.emoji,
     v_achat.categorie_nom,
     v_achat.catalogue_nom, v_achat.catalogue_emoji,
     v_achat.montant, v_achat.note, v_achat.achete_le,
     public.utilisateur_courant_id(), coalesce(v_supprimeur, 'Inconnu'));

  -- Supprimer
  delete from public.achats
  where id = p_id and restaurant_id = public.restaurant_courant();

  return 'supprime';
end;
$fn$;

revoke execute on function public.supprimer_achat(uuid) from public, anon, authenticated;
grant  execute on function public.supprimer_achat(uuid) to   authenticated;

-- -----------------------------------------------------------------------
-- 3. RPC lister le journal
-- -----------------------------------------------------------------------
create or replace function public.lister_suppressions_achats()
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
begin
  perform public.exiger_employe(array['manager', 'admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id',               j.id,
      'achat_id',         j.achat_id,
      'nom',              j.nom,
      'emoji',            j.emoji,
      'categorie_nom',    j.categorie_nom,
      'catalogue_nom',    j.catalogue_nom,
      'catalogue_emoji',  j.catalogue_emoji,
      'montant',          j.montant,
      'note',             j.note,
      'achete_le',        j.achete_le,
      'supprime_le',      j.supprime_le,
      'supprime_par_nom', j.supprime_par_nom
    ) order by j.supprime_le desc)
    from public.journal_suppressions_achats j
    where j.restaurant_id = public.restaurant_courant()
  ), '[]'::jsonb);
end;
$fn$;

revoke execute on function public.lister_suppressions_achats() from public, anon, authenticated;
grant  execute on function public.lister_suppressions_achats() to   authenticated;

-- 014 - Historique de l'ecran de preparation (lecture seule)
-- Prerequis : migrations 001 a 013. Relancable. Tout ou rien (transaction).
--
--   * lignes_commande.prete_le : heure a laquelle chaque article passe "pret"
--     (heure de fin de preparation par poste, meme pour une commande multi-postes).
--   * historique_cuisine() : commandes du jour dont tous les articles du poste
--     sont prets (terminees pour ce poste), avec l'heure de fin et le detail.

begin;

alter table public.lignes_commande add column if not exists prete_le timestamptz;

create or replace function public.horodater_ligne_prete()
returns trigger
language plpgsql
as $fn$
begin
  if new.statut_cuisine = 'prete' then
    if tg_op = 'INSERT' or old.statut_cuisine is distinct from 'prete' then
      new.prete_le := now();
    end if;
  else
    new.prete_le := null;
  end if;
  return new;
end;
$fn$;

drop trigger if exists trg_horodater_ligne_prete on public.lignes_commande;
create trigger trg_horodater_ligne_prete
before insert or update of statut_cuisine on public.lignes_commande
for each row execute function public.horodater_ligne_prete();

-- Lignes deja pretes avant cette migration : a defaut, l'heure "prete" de la commande
update public.lignes_commande lc
set prete_le = coalesce(c.prete_le, c.created_at)
from public.commandes c
where c.id = lc.commande_id
and lc.statut_cuisine = 'prete'
and lc.prete_le is null;

-- -----------------------------------------------------------------------------
-- Historique du jour du poste (ou de tous les postes pour manager / admin)
-- -----------------------------------------------------------------------------
create or replace function public.historique_cuisine()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_poste text;
  v_commandes jsonb;
begin
  v := public.exiger_employe(array['cuisinier', 'brochettier', 'manager', 'admin']);
  v_poste := public.poste_employe(v);

  select coalesce(jsonb_agg(to_jsonb(x) order by x.termine_le desc), '[]'::jsonb)
  into v_commandes
  from (
    select
      c.id, c.numero, c.type_commande, c.num_table, c.statut, c.created_at,
      u.nom as serveuse,
      l.termine_le,
      l.lignes
    from public.commandes c
    left join public.utilisateurs u on u.id = c.cree_par_id
    cross join lateral (
      select
        max(lc.prete_le) as termine_le,
        bool_and(lc.statut_cuisine = 'prete') as tout_pret,
        jsonb_agg(jsonb_build_object(
          'id', lc.id,
          'produit', p.nom,
          'activite_id', a.id,
          'activite', a.nom,
          'poste', a.poste_preparation,
          'quantite', lc.quantite,
          'statut', lc.statut_cuisine
        ) order by a.nom, p.nom) as lignes
      from public.lignes_commande lc
      join public.produits p on p.id = lc.produit_id
      join public.me_activites a on a.id = p.activite_id
      where lc.commande_id = c.id
      and a.poste_preparation <> 'aucun'
      and (v_poste is null or a.poste_preparation = v_poste)
    ) l
    where c.restaurant_id = v.restaurant_id
    and c.statut <> 'annulee'
    and c.created_at >= date_trunc('day', now())
    and l.lignes is not null
    and l.tout_pret
    order by l.termine_le desc nulls last
    limit 200
  ) x;

  return jsonb_build_object('poste', v_poste, 'commandes', v_commandes);
end;
$fn$;

revoke execute on function public.historique_cuisine() from public, anon;
grant execute on function public.historique_cuisine() to authenticated;

commit;

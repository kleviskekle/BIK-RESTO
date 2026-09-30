-- 045 - Rapport mensuel : CA, achats par catégorie, charges fixes, bénéfice net
-- Utilisé par le module « Rapport mensuel » pour la génération PDF / email comptable.

begin;

create or replace function public.rapport_mensuel(
  p_annee         int,
  p_mois          int,
  p_restaurant_id uuid default null
)
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare
  v_rest_id  uuid;
  v_debut    date;
  v_fin      date;
  v_result   jsonb;
begin
  perform public.exiger_employe(array['manager', 'admin']);

  -- Admin peut passer un restaurant_id explicite ; manager utilise le sien.
  v_rest_id := coalesce(p_restaurant_id, public.restaurant_courant());

  v_debut := make_date(p_annee, p_mois, 1);
  v_fin   := v_debut + interval '1 month';

  select jsonb_build_object(
    'annee',           p_annee,
    'mois',            p_mois,
    'restaurant_nom',  (select nom from public.restaurants where id = v_rest_id),

    -- ── Chiffre d'affaires ───────────────────────────────────────────────
    'ca', coalesce((
      select sum(lc.prix_unitaire_cfa * lc.quantite)
      from   public.commandes c
      join   public.lignes_commande lc on lc.commande_id = c.id
      where  c.restaurant_id = v_rest_id
        and  c.statut <> 'annulee'
        and  c.created_at::date >= v_debut
        and  c.created_at::date <  v_fin
    ), 0)::bigint,

    'nb_commandes', coalesce((
      select count(distinct c.id)
      from   public.commandes c
      where  c.restaurant_id = v_rest_id
        and  c.statut <> 'annulee'
        and  c.created_at::date >= v_debut
        and  c.created_at::date <  v_fin
    ), 0)::bigint,

    -- ── Achats fournisseurs ──────────────────────────────────────────────
    'achats_total', coalesce((
      select sum(a.montant)
      from   public.achats a
      where  a.restaurant_id = v_rest_id
        and  a.achete_le >= v_debut
        and  a.achete_le <  v_fin
    ), 0)::bigint,

    'achats_par_categorie', coalesce((
      select jsonb_agg(
        jsonb_build_object(
          'nom',     ca.nom,
          'emoji',   ca.emoji,
          'montant', s.total
        ) order by s.total desc
      )
      from (
        select a.categorie_id, sum(a.montant) as total
        from   public.achats a
        where  a.restaurant_id = v_rest_id
          and  a.achete_le >= v_debut
          and  a.achete_le <  v_fin
        group by a.categorie_id
      ) s
      join public.categories_achats ca on ca.id = s.categorie_id
    ), '[]'::jsonb),

    -- ── Charges fixes ────────────────────────────────────────────────────
    'charges_fixes', coalesce((
      select sum(cf.montant_mensuel)
      from   public.charges_fixes cf
      where  cf.restaurant_id = v_rest_id
    ), 0)::bigint,

    'charges_detail', coalesce((
      select jsonb_agg(
        jsonb_build_object('libelle', cf.libelle, 'montant', cf.montant_mensuel)
        order by cf.ordre_priorite
      )
      from public.charges_fixes cf
      where cf.restaurant_id = v_rest_id
    ), '[]'::jsonb)

  ) into v_result;

  -- Calculs dérivés (évite la duplication côté client).
  return v_result || jsonb_build_object(
    'benefice_net', (v_result->>'ca')::bigint
                  - (v_result->>'achats_total')::bigint
                  - (v_result->>'charges_fixes')::bigint,
    'solde',        (v_result->>'ca')::bigint
                  - (v_result->>'achats_total')::bigint
  );
end;
$fn$;

revoke execute on function public.rapport_mensuel(int, int, uuid) from public, anon;
grant  execute on function public.rapport_mensuel(int, int, uuid) to   authenticated;

commit;

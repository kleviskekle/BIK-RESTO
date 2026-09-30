-- 033 - Correctif : stats_charges_fixes ORDER BY id au lieu de cree_le
-- La fonction stats_charges_fixes référence cree_le dans son ORDER BY.
-- Si la table charges_fixes existait avant migration 030 sans cette colonne,
-- le RPC échoue même après l'avoir ajoutée (cache du plan).
-- Correctif : remplacer ORDER BY ... cree_le par ORDER BY ... id (PK, toujours présent).
-- Idempotent. Aucune table modifiée.

create or replace function public.stats_charges_fixes()
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare
  v_restaurant_id uuid        := public.restaurant_courant();
  v_debut_mois    timestamptz := date_trunc('month', now());
  v_ca_mois       integer;
  v_jours_ecoules integer;
  v_moyenne_jour  integer;
  v_result        jsonb;
begin
  perform public.exiger_employe(array['manager', 'admin']);

  select coalesce(sum(total_cfa), 0)::integer
  into   v_ca_mois
  from   public.commandes
  where  restaurant_id = v_restaurant_id
    and  encaisse_le  >= v_debut_mois
    and  statut       <> 'annulee';

  v_jours_ecoules := greatest(extract(day from now())::integer, 1);
  v_moyenne_jour  := v_ca_mois / v_jours_ecoules;

  with ordered as (
    select
      id, libelle, montant_mensuel, ordre_priorite,
      coalesce(
        sum(montant_mensuel) over (
          order by ordre_priorite, id
          rows between unbounded preceding and 1 preceding
        ), 0
      ) as cumul_avant
    from public.charges_fixes
    where restaurant_id = v_restaurant_id
  )
  select jsonb_build_object(
    'total_charges', coalesce((select sum(montant_mensuel) from public.charges_fixes where restaurant_id = v_restaurant_id), 0),
    'ca_mois',       v_ca_mois,
    'jours_ecoules', v_jours_ecoules,
    'moyenne_jour',  v_moyenne_jour,
    'par_charge', coalesce(jsonb_agg(
      jsonb_build_object(
        'id',              id,
        'libelle',         libelle,
        'montant_mensuel', montant_mensuel,
        'ordre_priorite',  ordre_priorite,
        'montant_couvert', least(greatest(v_ca_mois - cumul_avant, 0), montant_mensuel),
        'montant_restant', greatest(montant_mensuel - least(greatest(v_ca_mois - cumul_avant, 0), montant_mensuel), 0),
        'couverture_pct',  round(least(greatest(v_ca_mois - cumul_avant, 0), montant_mensuel)::numeric / montant_mensuel * 100),
        'jours_restants',  case
          when v_moyenne_jour > 0 and greatest(montant_mensuel - least(greatest(v_ca_mois - cumul_avant, 0), montant_mensuel), 0) > 0
          then ceil(greatest(montant_mensuel - least(greatest(v_ca_mois - cumul_avant, 0), montant_mensuel), 0)::numeric / v_moyenne_jour)::integer
          else null
        end
      ) order by ordre_priorite, id
    ), '[]')
  )
  into v_result
  from ordered;

  return coalesce(v_result, jsonb_build_object(
    'total_charges', 0, 'ca_mois', v_ca_mois,
    'jours_ecoules', v_jours_ecoules, 'moyenne_jour', v_moyenne_jour,
    'par_charge', '[]'::jsonb
  ));
end;
$fn$;

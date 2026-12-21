-- 088 - Historique des pourboires déjà versés aux serveuses (manager, admin)
-- ---------------------------------------------------------------------------
-- Le manager et l'admin voyaient le pourboire en cours de chaque serveuse
-- (pourboires_equipe, migrations 081 à 083), mais pas le détail de ce qui lui
-- a déjà été remis. Cette RPC liste les remises (lignes 'paiement' de
-- pourboire_transactions, écrites par payer_pourboire et payer_paie) : date,
-- montant, serveuse et personne qui a remis l'argent.
--
-- Lecture seule : aucune table, aucun INSERT/UPDATE/DELETE.
-- Prérequis : migrations 081 à 084. Relançable.
-- ---------------------------------------------------------------------------

create or replace function public.remises_pourboire(
  p_utilisateur_id uuid default null,
  p_limite         int  default 100
)
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v        public.utilisateurs%rowtype;
  v_limite int := least(greatest(coalesce(p_limite, 100), 1), 500);
begin
  v := public.exiger_employe(array['manager', 'admin']);

  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', r.id::text,
             'utilisateur_id', r.utilisateur_id::text,
             'serveuse', r.serveuse,
             'montant_cfa', r.montant_cfa,
             'remis_par', r.remis_par,
             'description', r.description,
             'cree_le', to_char(r.cree_le at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
           ) order by r.cree_le desc)
    from (
      select t.id, t.utilisateur_id, t.cree_le, t.description,
             (-t.montant_cfa)::int as montant_cfa,
             coalesce(nullif(trim(concat_ws(' ', u.prenom, u.nom_famille)), ''), u.nom) as serveuse,
             coalesce(nullif(trim(coalesce(p.prenom, '')), ''), p.nom) as remis_par
      from public.pourboire_transactions t
      join public.utilisateurs u on u.id = t.utilisateur_id
      left join public.utilisateurs p on p.id = t.cree_par_id
      where t.restaurant_id = v.restaurant_id
        and t.type = 'paiement'
        and (p_utilisateur_id is null or t.utilisateur_id = p_utilisateur_id)
      order by t.cree_le desc
      limit v_limite
    ) r
  ), '[]'::jsonb);
end;
$fn$;

revoke execute on function public.remises_pourboire(uuid, int) from public, anon;
grant  execute on function public.remises_pourboire(uuid, int) to authenticated;

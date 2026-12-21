-- 089 - Ventes encaissées de la semaine, jour par jour (tableau de bord)
-- ---------------------------------------------------------------------------
-- Petit graphique de la carte « Encaissé aujourd'hui » : pour chaque jour de
-- la semaine en cours (lundi -> dimanche, heure de Lomé), le chiffre
-- d'affaires encaissé et le nombre de commandes encaissées, avec les mêmes
-- chiffres du même jour la semaine précédente pour comparer.
--
-- Mêmes règles que tableau_bord_jour pour « Encaissé aujourd'hui » : une
-- commande compte le jour de son encaissement (encaisse_le), hors annulées,
-- pour la somme de total_cfa. Ainsi la barre du jour = le montant affiché.
-- Même contrôle d'accès que tableau_bord_jour (établissement du manager, ou
-- établissement autorisé, ou admin).
--
-- Lecture seule : aucune table, aucun INSERT/UPDATE/DELETE. Relançable.
-- ---------------------------------------------------------------------------

create or replace function public.ventes_semaine(p_restaurant_id uuid default null)
returns jsonb
language plpgsql stable security definer set search_path = public
as $fn$
declare
  v           public.utilisateurs%rowtype;
  v_rest_id   uuid;
  v_aujourdhui date := (now() at time zone 'Africa/Lome')::date;
  v_lundi     date;
  v_resultat  jsonb;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  v_rest_id := coalesce(p_restaurant_id, v.restaurant_id);
  if v_rest_id <> v.restaurant_id then
    if not exists (
      select 1 from public.acces_restaurants
      where utilisateur_id = v.id and restaurant_id = v_rest_id
    ) and v.role <> 'admin' then
      raise exception 'Accès refusé à cet établissement';
    end if;
  end if;

  v_lundi := date_trunc('week', v_aujourdhui::timestamp)::date;

  with par_jour as (
    select (c.encaisse_le at time zone 'Africa/Lome')::date as jour,
           sum(c.total_cfa) as ca,
           count(*) as nb
    from public.commandes c
    where c.restaurant_id = v_rest_id
      and c.statut <> 'annulee'
      and c.encaisse_le >= ((v_lundi - 7)::timestamp at time zone 'Africa/Lome')
      and c.encaisse_le <  ((v_lundi + 7)::timestamp at time zone 'Africa/Lome')
    group by 1
  )
  select jsonb_build_object(
    'debut', to_char(v_lundi, 'YYYY-MM-DD'),
    'aujourdhui', to_char(v_aujourdhui, 'YYYY-MM-DD'),
    'jours', jsonb_agg(jsonb_build_object(
               'jour', to_char(j.jour, 'YYYY-MM-DD'),
               'ca_encaisse', round(coalesce(t.ca, 0))::bigint,
               'nb_encaissees', coalesce(t.nb, 0)::int,
               'ca_semaine_precedente', round(coalesce(p.ca, 0))::bigint,
               'nb_semaine_precedente', coalesce(p.nb, 0)::int
             ) order by j.jour)
  )
  into v_resultat
  from (select (v_lundi + i) as jour from generate_series(0, 6) i) j
  left join par_jour t on t.jour = j.jour
  left join par_jour p on p.jour = j.jour - 7;

  return v_resultat;
end;
$fn$;

revoke execute on function public.ventes_semaine(uuid) from public, anon;
grant  execute on function public.ventes_semaine(uuid) to authenticated;

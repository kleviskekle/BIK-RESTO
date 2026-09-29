-- 013 - Les serveuses peuvent vendre les Brochettes.
-- La commande part au brochettier (poste grill) ; la serveuse glisse pour
-- recuperer et encaisser, comme pour la Cuisine, le Bar et le Glacier.
-- Relancable.

begin;

update public.me_activites
set visible_service = true
where lower(nom) like 'broch%';

commit;

select a.nom as activite, a.poste_preparation as poste, a.visible_service as vendue_par_serveuses
from public.me_activites a
join public.restaurants r on r.id = a.restaurant_id
where r.nom = 'Maquis Demo'
order by a.nom;

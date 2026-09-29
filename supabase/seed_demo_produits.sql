-- Produits de demonstration pour "Maquis Demo" : 5 activites + carte (prix en FCFA).
-- Le stock est suivi pour le Bar et le Mini-Market.
-- Relancable : ne cree pas de doublons.

begin;

do $fn$
declare
  v_resto uuid;
  v_activite uuid;
  v_act record;
  v_prod record;
begin
  select id into v_resto from public.restaurants where nom = 'Maquis Demo' limit 1;
  if v_resto is null then
    raise exception 'Executez d''abord seed_demo.sql (etablissement Maquis Demo introuvable)';
  end if;

  for v_act in
    select * from (values
      ('Fast-Food', 'Burgers, chawarmas, frites'),
      ('Brochettes', 'Grillades au feu de bois'),
      ('Glacier', 'Glaces et milkshakes'),
      ('Mini-Market', 'Epicerie de depannage'),
      ('Bar', 'Boissons')
    ) as t(nom, description)
  loop
    select id into v_activite
    from public.me_activites
    where restaurant_id = v_resto and nom = v_act.nom
    limit 1;

    if v_activite is null then
      insert into public.me_activites (restaurant_id, nom, description)
      values (v_resto, v_act.nom, v_act.description)
      returning id into v_activite;
    end if;

    for v_prod in
      select * from (values
        ('Fast-Food', 'Burger classique', 2500, false, 0),
        ('Fast-Food', 'Chawarma poulet', 2000, false, 0),
        ('Fast-Food', 'Frites', 1000, false, 0),
        ('Fast-Food', 'Hot-dog', 1500, false, 0),
        ('Brochettes', 'Brochette de boeuf', 500, false, 0),
        ('Brochettes', 'Brochette de poulet', 500, false, 0),
        ('Brochettes', 'Brochette de mouton', 700, false, 0),
        ('Brochettes', 'Alloco', 500, false, 0),
        ('Glacier', 'Glace 1 boule', 500, false, 0),
        ('Glacier', 'Glace 2 boules', 1000, false, 0),
        ('Glacier', 'Milkshake', 1500, false, 0),
        ('Mini-Market', 'Eau minerale 1,5 L', 500, true, 48),
        ('Mini-Market', 'Pain', 150, true, 30),
        ('Mini-Market', 'Lait concentre', 400, true, 24),
        ('Bar', 'Coca-Cola 33 cl', 500, true, 48),
        ('Bar', 'Biere 65 cl', 1000, true, 60),
        ('Bar', 'Jus de bissap', 500, false, 0),
        ('Bar', 'Jus de gingembre', 500, false, 0)
      ) as p(activite, nom, prix, suivi, stock)
      where p.activite = v_act.nom
    loop
      if not exists (
        select 1 from public.produits
        where activite_id = v_activite and nom = v_prod.nom
      ) then
        insert into public.produits (activite_id, nom, prix_vente_cfa, suivi_stock, stock_actuel, en_vente)
        values (v_activite, v_prod.nom, v_prod.prix, v_prod.suivi, v_prod.stock, true);
      end if;
    end loop;
  end loop;
end;
$fn$;

commit;

select a.nom as activite, p.nom as produit, p.prix_vente_cfa as prix_fcfa,
       case when p.suivi_stock then p.stock_actuel::text else '-' end as stock
from public.produits p
join public.me_activites a on a.id = p.activite_id
join public.restaurants r on r.id = a.restaurant_id
where r.nom = 'Maquis Demo'
order by a.nom, p.nom;

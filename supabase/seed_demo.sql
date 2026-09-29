-- Donnees de demonstration : 1 etablissement + 1 employe par role.
-- PIN : Serveuse 1111 / Cuisine 2222 / Manager 3333 / Admin 4444
-- (hashes automatiquement par le trigger de la migration 001)
-- Les roles sont lus dans la contrainte utilisateurs_role_check et adaptes
-- automatiquement (memes equivalences que l'application Flutter).
-- Relancable : ne cree pas de doublons.
-- A supprimer ou changer avant la mise en production.

begin;

-- Correctif : un hash bcrypt fait 60 caracteres (colonne en varchar(10) a l'origine).
-- Le trigger depend de la colonne : on le retire le temps de la conversion.
drop trigger if exists trg_hacher_code_pin on public.utilisateurs;

alter table public.utilisateurs alter column code_pin type text;

create trigger trg_hacher_code_pin
before insert or update of code_pin on public.utilisateurs
for each row execute function public.hacher_code_pin();

do $fn$
declare
  v_definition text;
  v_autorises text[];
  v_resto uuid;
  v_role text;
  v_employe record;
begin
  -- 1. Roles autorises par la contrainte (null = pas de contrainte)
  select pg_get_constraintdef(c.oid)
  into v_definition
  from pg_constraint c
  where c.conrelid = 'public.utilisateurs'::regclass
  and c.conname = 'utilisateurs_role_check';

  if v_definition is not null then
    select array_agg(m[1])
    into v_autorises
    from regexp_matches(v_definition, '''([^'']+)''', 'g') as m;
  end if;

  raise notice 'Roles autorises : %', coalesce(array_to_string(v_autorises, ', '), '(aucune contrainte)');

  -- 2. Etablissement de demonstration
  select id into v_resto from public.restaurants where nom = 'Maquis Demo' limit 1;
  if v_resto is null then
    insert into public.restaurants (nom, adresse, devise)
    values ('Maquis Demo', 'Adresse de demonstration', 'FCFA')
    returning id into v_resto;
  end if;

  -- 3. Un employe par role, avec le libelle accepte par la contrainte
  for v_employe in
    select *
    from (values
      ('Awa Serveuse', 'serveuse', '^serv', '1111'),
      ('Koffi Cuisine', 'cuisine', '(cuisin|chef|kds)', '2222'),
      ('Fatou Manager', 'manager', '(manag|gerant|g.rant|caiss)', '3333'),
      ('Ibrahim Admin', 'admin', '(admin|propri|patron)', '4444')
    ) as t(nom, role_defaut, motif, pin)
  loop
    if v_autorises is null then
      v_role := v_employe.role_defaut;
    else
      select r into v_role
      from unnest(v_autorises) with ordinality as a(r, ordre)
      where lower(r) ~ v_employe.motif
      order by ordre
      limit 1;
    end if;

    if v_role is null then
      raise notice 'IGNORE % : aucun role autorise ne correspond', v_employe.nom;
      continue;
    end if;

    if exists (
      select 1 from public.utilisateurs
      where nom = v_employe.nom and restaurant_id = v_resto
    ) then
      raise notice 'Deja present : %', v_employe.nom;
      continue;
    end if;

    insert into public.utilisateurs (nom, role, code_pin, restaurant_id, actif)
    values (v_employe.nom, v_role, v_employe.pin, v_resto, true);

    raise notice 'Cree : % -> role %', v_employe.nom, v_role;
  end loop;
end;
$fn$;

commit;

-- Recapitulatif (affiche dans les resultats du SQL Editor)
select
  u.nom as employe,
  u.role,
  case u.nom
    when 'Awa Serveuse' then '1111'
    when 'Koffi Cuisine' then '2222'
    when 'Fatou Manager' then '3333'
    when 'Ibrahim Admin' then '4444'
  end as pin_demo,
  (select string_agg(m[1], ', ')
   from regexp_matches(
     coalesce((select pg_get_constraintdef(c.oid) from pg_constraint c
               where c.conname = 'utilisateurs_role_check'
               and c.conrelid = 'public.utilisateurs'::regclass), ''),
     '''([^'']+)''', 'g') as m) as roles_autorises
from public.utilisateurs u
join public.restaurants r on r.id = u.restaurant_id
where r.nom = 'Maquis Demo'
order by pin_demo;

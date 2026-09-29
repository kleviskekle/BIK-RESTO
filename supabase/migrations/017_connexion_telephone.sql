-- 017 - Connexion par numero de telephone + code PIN, gestion des utilisateurs
-- Prerequis : migrations 001 a 016. Relancable. Tout ou rien (transaction).
--
--   * utilisateurs : telephone (unique, chiffres uniquement), prenom, nom_famille.
--     La colonne nom reste le nom affiche ("Prenom Nom") utilise partout.
--   * connexion_telephone(telephone, pin) : remplace le choix du profil.
--     Meme reponse si le numero est inconnu ou le PIN faux (pas de divulgation
--     des numeros). Blocage : 5 echecs par compte (5 min), 10 echecs par
--     appareil (15 min).
--   * lister_employes / connexion_pin ne sont plus accessibles depuis l'API.
--   * Gestion des utilisateurs (manager, admin) : liste, creation, modification,
--     reinitialisation du PIN, desactivation / reactivation.
--     Manager : comptes serveuse / cuisinier / brochettier uniquement.
--     Admin : tous les comptes de son etablissement.
--   * Comptes de demonstration : telephones 0100000001 a 0100000007.

begin;

-- ---------------------------------------------------------------------------
-- 1. Colonnes
-- ---------------------------------------------------------------------------
alter table public.utilisateurs add column if not exists telephone text;
alter table public.utilisateurs add column if not exists prenom text;
alter table public.utilisateurs add column if not exists nom_famille text;

create or replace function public.normaliser_telephone(p text)
returns text
language sql
immutable
as $fn$
  select nullif(regexp_replace(coalesce(p, ''), '[^0-9]', '', 'g'), '')
$fn$;

-- Numeros deja saisis : normalises, doublons eventuels neutralises
update public.utilisateurs
set telephone = public.normaliser_telephone(telephone)
where telephone is not null
and telephone is distinct from public.normaliser_telephone(telephone);

update public.utilisateurs u
set telephone = null
where u.telephone is not null
and exists (
  select 1 from public.utilisateurs a
  where a.telephone = u.telephone and a.id < u.id
);

create unique index if not exists utilisateurs_telephone_unique
  on public.utilisateurs (telephone)
  where telephone is not null;

-- Comptes de demonstration (un numero par compte, s'il est libre)
update public.utilisateurs u
set telephone = d.tel
from (values
  ('Awa Serveuse', '0100000001'),
  ('Koffi Cuisine', '0100000002'),
  ('Fatou Manager', '0100000003'),
  ('Ibrahim Admin', '0100000004'),
  ('Moussa Bar', '0100000005'),
  ('Seydou Brochettier', '0100000006'),
  ('Mariam Glacier', '0100000007')
) as d (nom, tel)
where u.nom = d.nom
and u.telephone is null
and not exists (select 1 from public.utilisateurs a where a.telephone = d.tel);

-- ---------------------------------------------------------------------------
-- 2. Anti force brute par appareil (session anonyme)
-- ---------------------------------------------------------------------------
create table if not exists public.tentatives_appareil (
  auth_uid uuid primary key,
  echecs int not null default 0,
  bloque_jusqu_a timestamptz
);
alter table public.tentatives_appareil enable row level security;

create or replace function public.echec_connexion_appareil(p_uid uuid)
returns int
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.tentatives_appareil%rowtype;
begin
  insert into public.tentatives_appareil as t (auth_uid, echecs)
  values (p_uid, 1)
  on conflict (auth_uid) do update
  set echecs = case when t.bloque_jusqu_a is not null then 1 else t.echecs + 1 end,
      bloque_jusqu_a = null
  returning * into v;

  if v.echecs >= 10 then
    update public.tentatives_appareil
    set echecs = 0, bloque_jusqu_a = now() + interval '15 minutes'
    where auth_uid = p_uid;
    return 900;
  end if;
  return 0;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- 3. Connexion par telephone + PIN
-- ---------------------------------------------------------------------------
create or replace function public.infos_employe(u public.utilisateurs)
returns jsonb
language sql
stable
security definer
set search_path = public
as $fn$
  select jsonb_build_object(
    'id', u.id,
    'nom', u.nom,
    'role', u.role,
    'restaurant_id', u.restaurant_id,
    'restaurant', (
      select jsonb_build_object('id', r.id, 'nom', r.nom)
      from public.restaurants r where r.id = u.restaurant_id
    )
  )
$fn$;

create or replace function public.connexion_telephone(p_telephone text, p_code_pin text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $fn$
declare
  v_uid uuid := auth.uid();
  v_tel text := public.normaliser_telephone(p_telephone);
  v_user public.utilisateurs%rowtype;
  v_appareil public.tentatives_appareil%rowtype;
  v_tentative public.tentatives_pin%rowtype;
  v_blocage int;
begin
  if v_uid is null then
    return jsonb_build_object('succes', false, 'erreur', 'NON_AUTHENTIFIE');
  end if;

  -- Appareil bloque (trop d'echecs, tous numeros confondus)
  select * into v_appareil from public.tentatives_appareil where auth_uid = v_uid;
  if v_appareil.bloque_jusqu_a is not null and v_appareil.bloque_jusqu_a > now() then
    return jsonb_build_object(
      'succes', false, 'erreur', 'COMPTE_BLOQUE',
      'secondes_restantes', ceil(extract(epoch from v_appareil.bloque_jusqu_a - now()))::int
    );
  end if;

  select * into v_user
  from public.utilisateurs
  where telephone = v_tel
  and coalesce(actif, true)
  and code_pin is not null;

  if not found then
    -- Temps de calcul comparable a un vrai controle (pas d'indice sur le numero)
    perform crypt(coalesce(p_code_pin, ''), gen_salt('bf', 10));
    v_blocage := public.echec_connexion_appareil(v_uid);
    if v_blocage > 0 then
      return jsonb_build_object('succes', false, 'erreur', 'COMPTE_BLOQUE', 'secondes_restantes', v_blocage);
    end if;
    return jsonb_build_object('succes', false, 'erreur', 'IDENTIFIANTS_INCORRECTS');
  end if;

  -- Compte bloque (trop d'echecs sur ce numero)
  select * into v_tentative from public.tentatives_pin where utilisateur_id = v_user.id;
  if v_tentative.bloque_jusqu_a is not null and v_tentative.bloque_jusqu_a > now() then
    return jsonb_build_object(
      'succes', false, 'erreur', 'COMPTE_BLOQUE',
      'secondes_restantes', ceil(extract(epoch from v_tentative.bloque_jusqu_a - now()))::int
    );
  end if;

  if v_user.code_pin <> crypt(coalesce(p_code_pin, ''), v_user.code_pin) then
    insert into public.tentatives_pin as t (utilisateur_id, echecs)
    values (v_user.id, 1)
    on conflict (utilisateur_id) do update
    set echecs = case when t.bloque_jusqu_a is not null then 1 else t.echecs + 1 end,
        bloque_jusqu_a = null
    returning * into v_tentative;

    v_blocage := public.echec_connexion_appareil(v_uid);
    if v_tentative.echecs >= 5 then
      update public.tentatives_pin
      set echecs = 0, bloque_jusqu_a = now() + interval '5 minutes'
      where utilisateur_id = v_user.id;
      v_blocage := greatest(v_blocage, 300);
    end if;
    if v_blocage > 0 then
      return jsonb_build_object('succes', false, 'erreur', 'COMPTE_BLOQUE', 'secondes_restantes', v_blocage);
    end if;
    return jsonb_build_object('succes', false, 'erreur', 'IDENTIFIANTS_INCORRECTS');
  end if;

  delete from public.tentatives_pin where utilisateur_id = v_user.id;
  delete from public.tentatives_appareil where auth_uid = v_uid;

  insert into public.sessions_employes (auth_uid, utilisateur_id, restaurant_id, ouverte_le)
  values (v_uid, v_user.id, v_user.restaurant_id, now())
  on conflict (auth_uid) do update
  set utilisateur_id = excluded.utilisateur_id,
      restaurant_id = excluded.restaurant_id,
      ouverte_le = excluded.ouverte_le;

  return jsonb_build_object('succes', true, 'employe', public.infos_employe(v_user));
end;
$fn$;

-- Employe connecte sur cet appareil (avec son etablissement)
create or replace function public.employe_courant()
returns jsonb
language sql
stable
security definer
set search_path = public
as $fn$
  select public.infos_employe(u)
  from public.sessions_employes s
  join public.utilisateurs u on u.id = s.utilisateur_id
  where s.auth_uid = auth.uid()
  and s.ouverte_le > now() - public.duree_session_employe()
  and coalesce(u.actif, true);
$fn$;

-- ---------------------------------------------------------------------------
-- 4. Gestion des utilisateurs
-- ---------------------------------------------------------------------------

-- Droit du gestionnaire connecte sur un compte (et sur le role vise).
create or replace function public.peut_gerer_role(p_gestionnaire text, p_role text)
returns boolean
language sql
immutable
as $fn$
  select case p_gestionnaire
    when 'admin' then p_role in ('admin', 'manager', 'serveuse', 'cuisinier', 'brochettier')
    when 'manager' then p_role in ('serveuse', 'cuisinier', 'brochettier')
    else false
  end
$fn$;

create or replace function public.utilisateurs_gestion()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_resultat jsonb;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', u.id,
           'nom', u.nom,
           'prenom', coalesce(u.prenom, split_part(u.nom, ' ', 1)),
           'nom_famille', coalesce(u.nom_famille, nullif(btrim(substr(u.nom, length(split_part(u.nom, ' ', 1)) + 1)), '')),
           'role', u.role,
           'telephone', u.telephone,
           'poste', public.poste_employe(u),
           'actif', coalesce(u.actif, true),
           'a_pin', u.code_pin is not null,
           'modifiable', u.id <> v.id and public.peut_gerer_role(v.role::text, u.role::text),
           'en_service_depuis', (
             select max(s.ouverte_le) from public.sessions_employes s
             where s.utilisateur_id = u.id
             and s.ouverte_le > now() - public.duree_session_employe()
           ),
           'caisse_ouverte', exists (
             select 1 from public.sessions_caisse sc
             where sc.serveuse_id = u.id and sc.statut = 'ouverte'
           )
         ) order by coalesce(u.actif, true) desc, u.role, u.nom), '[]'::jsonb)
  into v_resultat
  from public.utilisateurs u
  where u.restaurant_id = v.restaurant_id;

  return v_resultat;
end;
$fn$;

-- Compte cible modifiable par le gestionnaire connecte (sinon exception).
create or replace function public.compte_gere(p_id uuid)
returns public.utilisateurs
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_cible public.utilisateurs%rowtype;
begin
  v := public.exiger_employe(array['manager', 'admin']);
  select * into v_cible from public.utilisateurs where id = p_id and restaurant_id = v.restaurant_id;
  if not found then
    raise exception 'UTILISATEUR_INTROUVABLE';
  end if;
  if v_cible.id = v.id then
    raise exception 'AUTO_MODIFICATION';
  end if;
  if not public.peut_gerer_role(v.role::text, v_cible.role::text) then
    raise exception 'ROLE_INTERDIT';
  end if;
  return v_cible;
end;
$fn$;

create or replace function public.verifier_pin(p_code_pin text)
returns void
language plpgsql
as $fn$
begin
  if p_code_pin is null or p_code_pin !~ '^[0-9]{4,6}$' then
    raise exception 'PIN_INVALIDE';
  end if;
end;
$fn$;

-- Cree (p_id null, PIN obligatoire) ou modifie un employe. Renvoie son id.
create or replace function public.enregistrer_utilisateur(
  p_id uuid,
  p_prenom text,
  p_nom text,
  p_role text,
  p_telephone text,
  p_code_pin text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v public.utilisateurs%rowtype;
  v_cible public.utilisateurs%rowtype;
  v_prenom text := btrim(coalesce(p_prenom, ''));
  v_nom text := btrim(coalesce(p_nom, ''));
  v_role text := lower(btrim(coalesce(p_role, '')));
  v_tel text := public.normaliser_telephone(p_telephone);
  v_id uuid;
begin
  v := public.exiger_employe(array['manager', 'admin']);

  if length(v_prenom) < 1 or length(v_prenom) > 60 then
    raise exception 'PRENOM_INVALIDE';
  end if;
  if length(v_nom) < 1 or length(v_nom) > 60 then
    raise exception 'NOM_FAMILLE_INVALIDE';
  end if;
  if v_role not in ('admin', 'manager', 'serveuse', 'cuisinier', 'brochettier') then
    raise exception 'ROLE_INVALIDE';
  end if;
  if not public.peut_gerer_role(v.role::text, v_role) then
    raise exception 'ROLE_INTERDIT';
  end if;
  if v_tel is null or length(v_tel) < 8 or length(v_tel) > 15 then
    raise exception 'TELEPHONE_INVALIDE';
  end if;
  if exists (select 1 from public.utilisateurs where telephone = v_tel and id is distinct from p_id) then
    raise exception 'TELEPHONE_EXISTE';
  end if;

  if p_id is null then
    perform public.verifier_pin(p_code_pin);
    insert into public.utilisateurs (nom, prenom, nom_famille, role, telephone, code_pin, restaurant_id, actif)
    values (v_prenom || ' ' || v_nom, v_prenom, v_nom, v_role, v_tel, p_code_pin, v.restaurant_id, true)
    returning id into v_id;
    return v_id;
  end if;

  v_cible := public.compte_gere(p_id);
  update public.utilisateurs
  set nom = v_prenom || ' ' || v_nom,
      prenom = v_prenom,
      nom_famille = v_nom,
      role = v_role,
      telephone = v_tel
  where id = v_cible.id;

  if nullif(p_code_pin, '') is not null then
    perform public.verifier_pin(p_code_pin);
    update public.utilisateurs set code_pin = p_code_pin where id = v_cible.id;
    delete from public.tentatives_pin where utilisateur_id = v_cible.id;
  end if;
  return v_cible.id;
end;
$fn$;

-- Nouveau PIN : deconnecte l'employe partout, debloque son compte.
create or replace function public.reinitialiser_pin(p_id uuid, p_code_pin text)
returns void
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_cible public.utilisateurs%rowtype;
begin
  v_cible := public.compte_gere(p_id);
  perform public.verifier_pin(p_code_pin);
  update public.utilisateurs set code_pin = p_code_pin where id = v_cible.id;
  delete from public.tentatives_pin where utilisateur_id = v_cible.id;
  delete from public.sessions_employes where utilisateur_id = v_cible.id;
end;
$fn$;

-- Desactivation (deconnexion immediate) / reactivation.
create or replace function public.definir_actif_utilisateur(p_id uuid, p_actif boolean)
returns void
language plpgsql
security definer
set search_path = public
as $fn$
declare
  v_cible public.utilisateurs%rowtype;
begin
  v_cible := public.compte_gere(p_id);
  update public.utilisateurs set actif = coalesce(p_actif, true) where id = v_cible.id;
  if not coalesce(p_actif, true) then
    delete from public.sessions_employes where utilisateur_id = v_cible.id;
  end if;
end;
$fn$;

-- ---------------------------------------------------------------------------
-- 5. Droits
-- ---------------------------------------------------------------------------
-- Plus de liste des profils ni de connexion par identifiant depuis l'API
revoke execute on function public.lister_employes(uuid) from public, anon, authenticated;
revoke execute on function public.connexion_pin(uuid, text) from public, anon, authenticated;

revoke execute on function public.echec_connexion_appareil(uuid) from public, anon, authenticated;
revoke execute on function public.infos_employe(public.utilisateurs) from public, anon, authenticated;
revoke execute on function public.compte_gere(uuid) from public, anon, authenticated;

revoke execute on function public.connexion_telephone(text, text) from public, anon;
revoke execute on function public.employe_courant() from public, anon;
revoke execute on function public.utilisateurs_gestion() from public, anon;
revoke execute on function public.enregistrer_utilisateur(uuid, text, text, text, text, text) from public, anon;
revoke execute on function public.reinitialiser_pin(uuid, text) from public, anon;
revoke execute on function public.definir_actif_utilisateur(uuid, boolean) from public, anon;

grant execute on function public.connexion_telephone(text, text) to authenticated;
grant execute on function public.employe_courant() to authenticated;
grant execute on function public.utilisateurs_gestion() to authenticated;
grant execute on function public.enregistrer_utilisateur(uuid, text, text, text, text, text) to authenticated;
grant execute on function public.reinitialiser_pin(uuid, text) to authenticated;
grant execute on function public.definir_actif_utilisateur(uuid, boolean) to authenticated;

commit;

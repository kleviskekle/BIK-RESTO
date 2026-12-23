-- 093 : Menus du moment plus nombreux et plus variés (demande du 23 déc. 2026).
--
-- Avant : un menu par plat très vendu, seulement « plat + accompagnement »
-- (moteur des popups, réglé en 087 pour ne jamais mélanger plats et boissons).
-- Résultat : 2 menus à l'écran le 23 déc. au matin.
--
-- Maintenant, chaque menu a un mode, sur place ou à emporter, tiré des ventes
-- réelles (60 jours) :
--   - un plat n'entre dans les menus d'un mode que s'il y fait ≥ 35 % de ses
--     ventes (le shawarma, emporté à 84 %, n'a que des menus à emporter) ;
--   - un ajout doit s'y vendre aussi (≥ 20 %, ≥ 40 % pour une boisson) ;
--   - jamais de bière dans un menu à emporter.
-- Pour les 5 plats les plus vendus de chaque mode, le moteur prépare :
--   - Duo gagnant      plat + accompagnement (déjà vendus ensemble ≥ 3 fois)
--   - Plat + bière     sur place
--   - Plat + boisson   boisson fraîche / cocktail
--   - Plat + glace
--   - Menu complet     plat + accompagnement + boisson ou glace,
--                      sinon plat + boisson + glace
-- « Pris avec ce plat » : sur place = même commande, ou même serveuse à moins
-- de 20 minutes (plats et boissons partent souvent sur deux commandes) ;
-- à emporter = même commande.
-- Parmi les 3 meilleurs choix de chaque mélange, la sélection tourne chaque
-- jour et à chaque moment de la journée. Les cartes alternent plats, modes et
-- mélanges. Stock (≥ 2) et articles en vente vérifiés comme avant.
--
-- Commission affichée = calcul du combiné dans enregistrer_suggestions_commande
-- (combo_commission_percent + boosts, plafonné par la marge).
-- Format JSON inchangé (anciennes APK compatibles) + champs genre, mode,
-- titre, achetes_ensemble, activite_id des articles.
-- Aucune table modifiée. Le manager voit aussi les menus (il n'appelle plus
-- suggestion_produits, qui ne répond pas au manager depuis 087).

create or replace function public.menus_du_moment(p_limite int default 12)
returns jsonb
language plpgsql volatile security definer set search_path = public
as $fn$
declare
  v        public.utilisateurs%rowtype;
  prm      public.suggestion_parametres;
  v_lim    int;
  v_heure  int := extract(hour from now() at time zone 'Africa/Douala')::int;
  v_graine text;
  res      jsonb;
begin
  v := public.exiger_employe(array['serveuse', 'brochettier', 'manager', 'admin']);
  prm := public.sugg_parametres(v.restaurant_id);
  v_lim := greatest(1, least(coalesce(p_limite, 12), 16));
  -- La sélection tourne : change chaque jour et à chaque moment de la journée.
  v_graine := to_char(now() at time zone 'Africa/Douala', 'YYYY-MM-DD')
              || '-' || public.sugg_tranche(v_heure)::text;

  with
  carte as (
    select p.id, p.nom::text nom, round(p.prix_vente_cfa)::int prix,
           nullif(trim(p.image_url), '')::text image_url,
           a.nom::text activite_nom, a.id activite_id,
           public.sugg_famille(a.nom, a.poste_preparation, p.nom, p.prix_vente_cfa) famille,
           p.prix_vente_cfa - public.sugg_cout(p.prix_vente_cfa, p.prix_achat, prm.taux_cout_defaut_percent) marge,
           case when coalesce(p.suivi_stock, false) then coalesce(p.stock_actuel, 0) end stock
    from public.produits p
    join public.me_activites a on a.id = p.activite_id
    where a.restaurant_id = v.restaurant_id
      and coalesce(p.en_vente, true) and not coalesce(p.archive, false)
      and coalesce(a.visible_service, true)
      and p.prix_vente_cfa > 0
      and (not coalesce(p.suivi_stock, false) or coalesce(p.stock_actuel, 0) >= 2)
  ),
  carte2 as (
    select c.*,
           (c.famille = 'boisson' and lower(c.nom) similar to
             '%(beaufort|lager|pils|castel|guin|doppel|djama|desperados|awooyo|awoyo|biere|bière|heineken|flag|33 export)%') est_biere,
           (c.famille = 'boisson' and lower(c.nom) similar to '%(cocktail)%') est_cocktail
    from carte c
  ),
  lignes as (
    select c.id cid, c.cree_par_id u,
           case when c.type_commande = 'sur_place' then 'sur_place' else 'emporter' end mode,
           c.created_at h, lc.produit_id pid, lc.quantite q
    from public.lignes_commande lc
    join public.commandes c on c.id = lc.commande_id
    where c.restaurant_id = v.restaurant_id and c.statut <> 'annulee'
      and c.created_at >= now() - interval '60 days'
  ),
  -- Comment chaque article se vend : sur place ou à emporter (60 jours).
  ventes as (
    select pid,
           sum(q) filter (where h >= now() - interval '30 days') q30,
           sum(q) tot,
           coalesce(sum(q) filter (where mode = 'sur_place'), 0) q_sp,
           coalesce(sum(q) filter (where mode = 'emporter'), 0) q_emp
    from lignes group by pid
  ),
  modes(mode) as (values ('sur_place'), ('emporter')),
  -- Un article va dans un menu d'un mode s'il s'y vend vraiment : ≥ 5 unités
  -- et ≥ 20 % de ses ventes (≥ 40 % pour une boisson). Voir aussi cand.
  compat as (
    select ve.pid, m.mode,
           case m.mode when 'sur_place' then ve.q_sp else ve.q_emp end q_mode,
           case m.mode when 'sur_place' then ve.q_sp else ve.q_emp end::numeric / greatest(ve.tot, 1) part
    from ventes ve cross join modes m
  ),
  -- Plats : les 5 plus vendus de chaque mode, s'ils y font ≥ 35 % de leurs
  -- ventes (le shawarma, surtout emporté, n'a que des menus à emporter).
  plats as (
    select * from (
      select c.*, co.mode, co.q_mode, ve.q30, public.sugg_plat_complet(c.nom) complet,
             row_number() over (partition by co.mode order by co.q_mode desc, c.prix desc) - 1 idx
      from carte2 c
      join ventes ve on ve.pid = c.id
      join compat co on co.pid = c.id
      where c.famille = 'plat' and coalesce(ve.q30, 0) >= 3
        and co.q_mode >= 5 and co.part >= 0.35
    ) x where idx < 5
  ),
  -- Achetés ensemble. Sur place : même commande, ou même serveuse à moins
  -- de 20 minutes (plats et boissons partent souvent sur deux commandes).
  -- À emporter : même commande.
  paires as (
    select x.mode, x.pid plat_id, y.pid autre_id,
           count(distinct x.cid) filter (where x.cid = y.cid) n_meme,
           count(distinct x.cid) n
    from lignes x
    join lignes y on y.pid <> x.pid and y.mode = x.mode
     and (y.cid = x.cid
          or (x.mode = 'sur_place' and y.u = x.u
              and y.h between x.h - interval '20 minutes' and x.h + interval '20 minutes'))
    where x.pid in (select id from plats)
    group by 1, 2, 3
  ),
  -- Pour chaque plat, mode et type d'ajout : candidats compatibles avec le
  -- mode, classés par ventes communes puis ventes dans ce mode ; on en garde
  -- 3 et on tourne entre eux.
  cand as (
    select pl.id plat_id, pl.mode, k.genre, c.id autre_id,
           row_number() over (partition by pl.id, pl.mode, k.genre
                              order by coalesce(pa.n, 0) desc, co.q_mode desc, c.prix desc) rang,
           coalesce(pa.n, 0) n, coalesce(pa.n_meme, 0) n_meme
    from plats pl
    cross join lateral (values ('accomp'), ('biere'), ('fraiche'), ('dessert')) k(genre)
    join carte2 c on case k.genre
                       when 'accomp'  then c.famille = 'accompagnement'
                       when 'biere'   then c.est_biere
                       when 'fraiche' then c.famille = 'boisson' and not c.est_biere
                       else c.famille = 'dessert' end
    join compat co on co.pid = c.id and co.mode = pl.mode and co.q_mode >= 5
                  and co.part >= case when c.famille = 'boisson' then 0.40 else 0.20 end
                  -- La bière se boit sur place : jamais dans un menu à emporter.
                  and not (c.est_biere and pl.mode = 'emporter')
    left join paires pa on pa.mode = pl.mode and pa.plat_id = pl.id and pa.autre_id = c.id
  ),
  choix as (
    select c.plat_id, c.mode, c.genre, c.autre_id, c.n, c.n_meme
    from cand c
    where c.rang = 1 + (abs(hashtext(v_graine || c.plat_id::text || c.mode || c.genre))
                        % least(3, (select count(*) from cand c2
                                    where c2.plat_id = c.plat_id and c2.mode = c.mode
                                      and c2.genre = c.genre)))
  ),
  menus as (
    -- Duo plat + accompagnement : seulement s'il se vend déjà ensemble.
    select pl.id plat_id, pl.mode, 'duo'::text genre, array[ch.autre_id] items, ch.n support
    from plats pl join choix ch on ch.plat_id = pl.id and ch.mode = pl.mode
                               and ch.genre = 'accomp' and ch.n_meme >= 3
    union all
    select pl.id, pl.mode, case ch.genre when 'biere' then 'biere'
                                         when 'fraiche' then 'boisson' else 'dessert' end,
           array[ch.autre_id], ch.n
    from plats pl join choix ch on ch.plat_id = pl.id and ch.mode = pl.mode
                               and ch.genre in ('biere', 'fraiche', 'dessert')
    union all
    -- Menu complet : plat + accompagnement + boisson (ou glace) quand le duo
    -- se vend déjà ensemble, sinon plat + boisson + glace.
    select pl.id, pl.mode, 'trio',
           case when a.autre_id is not null and a.n_meme >= 3
                then array[a.autre_id,
                           case when (abs(hashtext(v_graine || pl.id::text || pl.mode)) % 2) = 0
                                then coalesce(b.autre_id, f.autre_id, d.autre_id)
                                else coalesce(f.autre_id, b.autre_id, d.autre_id) end]
                else array[coalesce(f.autre_id, b.autre_id), d.autre_id] end,
           0
    from plats pl
    left join choix a on a.plat_id = pl.id and a.mode = pl.mode and a.genre = 'accomp'
    left join choix b on b.plat_id = pl.id and b.mode = pl.mode and b.genre = 'biere'
    left join choix f on f.plat_id = pl.id and f.mode = pl.mode and f.genre = 'fraiche'
    left join choix d on d.plat_id = pl.id and d.mode = pl.mode and d.genre = 'dessert'
  ),
  menus_ok as (
    select m.*, pl.idx ordre_plat,
           (select array_agg(i order by i) from unnest(m.items) i) cle
    from menus m join plats pl on pl.id = m.plat_id and pl.mode = m.mode
    where array_position(m.items, null) is null and cardinality(m.items) >= 1
  ),
  uniques as (
    select distinct on (plat_id, mode, cle) * from menus_ok order by plat_id, mode, cle, genre
  ),
  -- On alterne plats, modes et mélanges : les premières cartes montrent déjà
  -- des plats différents, sur place et à emporter, avec des mélanges différents.
  classes as (
    select u.*,
           row_number() over (partition by u.plat_id, u.mode
                              order by (case u.genre when 'biere' then 0 when 'duo' then 1 when 'trio' then 2
                                                     when 'boisson' then 3 else 4 end
                                        + 5 - (u.ordre_plat % 5)) % 5) tour
    from uniques u
  ),
  limites as (
    select * from classes
    order by tour, ordre_plat, mode desc
    limit v_lim
  ),
  detail as (
    select l.plat_id, l.mode, l.genre, l.tour, l.ordre_plat, l.support,
           jsonb_agg(jsonb_build_object(
             'produit_id', c.id::text, 'nom', c.nom, 'prix', c.prix, 'famille', c.famille,
             'activite_id', c.activite_id::text, 'activite_nom', c.activite_nom,
             'image_url', c.image_url, 'stock', c.stock) order by o.ord) items,
           sum(c.prix) prix_ajout,
           sum(c.marge) marge,
           max(coalesce(b.bonus_percent, 0)) bonus_pct,
           sum(coalesce(b.bonus_cfa, 0)) bonus_cfa,
           bool_or(c.est_cocktail) cocktail,
           bool_or(c.famille = 'dessert' and lower(c.nom) like '%glace%') glace,
           count(*) n
    from limites l
    cross join lateral unnest(l.items) with ordinality o(pid, ord)
    join carte2 c on c.id = o.pid
    cross join lateral public.sugg_boost(v.restaurant_id, c.id) b
    group by 1, 2, 3, 4, 5, 6
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'plat', jsonb_build_object('produit_id', pl.id::text, 'nom', pl.nom, 'prix', pl.prix,
                                      'image_url', pl.image_url, 'activite_nom', pl.activite_nom,
                                      'activite_id', pl.activite_id::text, 'famille', pl.famille),
           'items', d.items,
           'type', case when d.n >= 2 then 'repas_complet' else 'duo' end,
           'genre', d.genre,
           'mode', d.mode,
           'titre', case d.genre
                      when 'duo'     then 'Duo gagnant'
                      when 'biere'   then 'Plat + bière'
                      when 'boisson' then case when d.cocktail then 'Plat + cocktail' else 'Plat + boisson' end
                      when 'dessert' then case when d.glace then 'Plat + glace' else 'Plat + dessert' end
                      else 'Menu complet' end,
           'prix_ajout', d.prix_ajout,
           'prix_menu', pl.prix + d.prix_ajout,
           -- Même calcul que enregistrer_suggestions_commande (combiné).
           'commission_cfa', greatest(0, least(
               round(d.prix_ajout * (prm.combo_commission_percent + d.bonus_pct) / 100.0)::int + d.bonus_cfa,
               floor(d.marge - prm.marge_min_cfa)::int)),
           'achetes_ensemble', d.support,
           'taux_conversion_percent', 0
         ) order by d.tour, d.ordre_plat, d.mode desc), '[]'::jsonb)
    into res
  from detail d join plats pl on pl.id = d.plat_id and pl.mode = d.mode;

  return res;
end;
$fn$;

revoke execute on function public.menus_du_moment(int) from public, anon;
grant  execute on function public.menus_du_moment(int) to authenticated;

notify pgrst, 'reload schema';

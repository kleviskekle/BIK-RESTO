-- 093 : Menus du moment plus nombreux et plus variés (demande du 23 déc. 2026).
--
-- Avant : un menu par plat très vendu, seulement « plat + accompagnement »
-- (moteur des popups, réglé en 087 pour ne jamais mélanger plats et boissons).
-- Résultat : 2 menus à l'écran le 23 déc. au matin.
--
-- Maintenant, pour les 8 plats les plus vendus (30 jours), le moteur prépare :
--   - Duo gagnant      plat + accompagnement (déjà vendus ensemble ≥ 3 fois)
--   - Plat + bière     bière la plus prise avec ce plat
--   - Plat + boisson   boisson fraîche / cocktail
--   - Plat + glace     glace en stock
--   - Menu complet     plat + accompagnement + boisson, ou plat + boisson + glace
-- « Pris avec ce plat » = même commande, ou même serveuse sur place à moins de
-- 20 minutes (ici plats et boissons partent souvent sur deux commandes).
-- Parmi les 3 meilleurs choix de chaque mélange, la sélection tourne chaque
-- jour et à chaque moment de la journée. Les cartes alternent plats et
-- mélanges. Stock (≥ 2) et articles en vente vérifiés comme avant.
--
-- Commission affichée = calcul du combiné dans enregistrer_suggestions_commande
-- (combo_commission_percent + boosts, plafonné par la marge).
-- Format JSON inchangé (anciennes APK compatibles) + champs genre, titre,
-- achetes_ensemble, activite_id des articles.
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
    select c.id cid, c.cree_par_id u, c.type_commande t, c.created_at h, lc.produit_id pid, lc.quantite q
    from public.lignes_commande lc
    join public.commandes c on c.id = lc.commande_id
    where c.restaurant_id = v.restaurant_id and c.statut <> 'annulee'
      and c.created_at >= now() - interval '60 days'
  ),
  ventes as (
    select pid, sum(q) filter (where h >= now() - interval '30 days') q30, sum(q) q60
    from lignes group by pid
  ),
  plats as (
    select c.*, coalesce(ve.q30, 0) q30, public.sugg_plat_complet(c.nom) complet
    from carte2 c join ventes ve on ve.pid = c.id
    where c.famille = 'plat' and coalesce(ve.q30, 0) >= 3
    order by ve.q30 desc, c.prix desc
    limit 8
  ),
  -- Ensemble acheté : même commande, ou même serveuse sur place à moins de
  -- 20 minutes (ici plats et boissons partent souvent sur deux commandes).
  paires as (
    select x.pid plat_id, y.pid autre_id,
           count(distinct x.cid) filter (where x.cid = y.cid) n_meme,
           count(distinct x.cid) n
    from lignes x
    join lignes y on y.pid <> x.pid
     and (y.cid = x.cid
          or (x.t = 'sur_place' and y.t = 'sur_place' and y.u = x.u
              and y.h between x.h - interval '20 minutes' and x.h + interval '20 minutes'))
    where x.pid in (select id from plats)
    group by 1, 2
  ),
  -- Pour chaque plat et chaque type d'ajout : candidats classés par ventes
  -- communes puis ventes seules ; on en garde 3 et on tourne entre eux.
  cand as (
    select pl.id plat_id, k.genre, c.id autre_id,
           row_number() over (partition by pl.id, k.genre
                              order by coalesce(pa.n, 0) desc, coalesce(ve.q30, 0) desc, c.prix desc) rang,
           coalesce(pa.n, 0) n, coalesce(pa.n_meme, 0) n_meme
    from plats pl
    cross join lateral (values ('accomp'), ('biere'), ('fraiche'), ('dessert')) k(genre)
    join carte2 c on case k.genre
                       when 'accomp'  then c.famille = 'accompagnement'
                       when 'biere'   then c.est_biere
                       when 'fraiche' then c.famille = 'boisson' and not c.est_biere
                       else c.famille = 'dessert' end
    left join paires pa on pa.plat_id = pl.id and pa.autre_id = c.id
    left join ventes ve on ve.pid = c.id
    where coalesce(ve.q30, 0) > 0 or coalesce(pa.n, 0) > 0
  ),
  choix as (
    select c.plat_id, c.genre, c.autre_id, c.n, c.n_meme
    from cand c
    where c.rang = 1 + (abs(hashtext(v_graine || c.plat_id::text || c.genre))
                        % least(3, (select count(*) from cand c2
                                    where c2.plat_id = c.plat_id and c2.genre = c.genre)))
  ),
  menus as (
    -- Duo plat + accompagnement : seulement s'il se vend déjà ensemble.
    select pl.id plat_id, 'duo'::text genre, array[ch.autre_id] items, ch.n support
    from plats pl join choix ch on ch.plat_id = pl.id and ch.genre = 'accomp' and ch.n_meme >= 3
    union all
    select pl.id, 'biere', array[ch.autre_id], ch.n
    from plats pl join choix ch on ch.plat_id = pl.id and ch.genre = 'biere'
    union all
    select pl.id, 'boisson', array[ch.autre_id], ch.n
    from plats pl join choix ch on ch.plat_id = pl.id and ch.genre = 'fraiche'
    union all
    select pl.id, 'dessert', array[ch.autre_id], ch.n
    from plats pl join choix ch on ch.plat_id = pl.id and ch.genre = 'dessert'
    union all
    -- Menu complet : plat + accompagnement + boisson quand le duo se vend
    -- déjà ensemble, sinon plat + boisson + glace.
    select pl.id, 'trio',
           case when a.autre_id is not null and a.n_meme >= 3
                then array[a.autre_id, case when (abs(hashtext(v_graine || pl.id::text)) % 2) = 0
                                            then coalesce(b.autre_id, f.autre_id)
                                            else coalesce(f.autre_id, b.autre_id) end]
                else array[coalesce(f.autre_id, b.autre_id), d.autre_id] end,
           0
    from plats pl
    left join choix a on a.plat_id = pl.id and a.genre = 'accomp'
    left join choix b on b.plat_id = pl.id and b.genre = 'biere'
    left join choix f on f.plat_id = pl.id and f.genre = 'fraiche'
    left join choix d on d.plat_id = pl.id and d.genre = 'dessert'
  ),
  menus_ok as (
    select m.*, pl.q30 plat_q30,
           (select array_agg(i order by i) from unnest(m.items) i) cle
    from menus m join plats pl on pl.id = m.plat_id
    where array_position(m.items, null) is null and cardinality(m.items) >= 1
  ),
  uniques as (
    select distinct on (plat_id, cle) * from menus_ok order by plat_id, cle, genre
  ),
  -- On alterne plats et genres : les premières cartes montrent déjà des
  -- plats différents avec des mélanges différents.
  rangs_plats as (
    select id, row_number() over (order by q30 desc, prix desc) - 1 idx from plats
  ),
  classes as (
    select u.*,
           row_number() over (partition by u.plat_id
                              order by (case u.genre when 'biere' then 0 when 'duo' then 1 when 'trio' then 2
                                                     when 'boisson' then 3 else 4 end + 5 - (rp.idx % 5)) % 5) tour,
           rp.idx ordre_plat
    from uniques u join rangs_plats rp on rp.id = u.plat_id
  ),
  limites as (
    select * from classes
    order by tour, ordre_plat
    limit v_lim
  ),
  detail as (
    select l.plat_id, l.genre, l.tour, l.ordre_plat, l.support,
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
    group by 1, 2, 3, 4, 5
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'plat', jsonb_build_object('produit_id', pl.id::text, 'nom', pl.nom, 'prix', pl.prix,
                                      'image_url', pl.image_url, 'activite_nom', pl.activite_nom,
                                      'activite_id', pl.activite_id::text, 'famille', pl.famille),
           'items', d.items,
           'type', case when d.n >= 2 then 'repas_complet' else 'duo' end,
           'genre', d.genre,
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
         ) order by d.tour, d.ordre_plat), '[]'::jsonb)
    into res
  from detail d join plats pl on pl.id = d.plat_id;

  return res;
end;
$fn$;

revoke execute on function public.menus_du_moment(int) from public, anon;
grant  execute on function public.menus_du_moment(int) to authenticated;

notify pgrst, 'reload schema';

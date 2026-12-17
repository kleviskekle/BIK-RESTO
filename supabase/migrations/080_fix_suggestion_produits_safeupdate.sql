-- 080 : correctif moteur de suggestions (Menu Top)
--
-- Cause : suggestion_produits() faisait deux UPDATE sur la table temporaire
-- tmp_sugg_cand sans clause WHERE. Les appels venant de l'app passent par
-- PostgREST, dont le rôle `authenticator` charge l'extension pg-safeupdate :
-- elle rejette tout UPDATE/DELETE sans WHERE ("UPDATE requires a WHERE clause",
-- code 21000). L'appel RPC renvoyait donc une erreur 400 et aucune suggestion
-- n'était affichée ni enregistrée. Les tests faits depuis l'éditeur SQL ne
-- voyaient pas le problème car safeupdate n'y est pas chargé.
--
-- Correctif : ajout de `where true` sur ces deux UPDATE. Le reste de la
-- fonction est identique à la version en production (079a à 079j).
-- Les droits d'exécution existants sont conservés par CREATE OR REPLACE.

create or replace function public.suggestion_produits(
  p_produit_ids jsonb,
  p_commande_id uuid default null
)
returns jsonb
language plpgsql
volatile
security definer
set search_path to 'public'
as $fn$
declare
  v              public.utilisateurs%rowtype;
  prm            public.suggestion_parametres;
  v_ids          uuid[];
  v_decl         uuid;
  v_decl_nom     text;
  v_decl_famille text;
  v_heure        int;
  v_dow          int;
  v_tranche      int;
  v_weekend      bool;
  v_charge_30    int;
  v_moy_30       numeric;
  v_contexte     text;
  v_panier_total numeric;
  v_a_plat       bool;
  v_a_boisson    bool;
  v_a_accomp     bool;
  v_plat_complet bool;
  v_m            numeric;
  v_best         jsonb;
  v_combo        jsonb;
  v_regle        jsonb;
begin
  v := public.exiger_employe(array['serveuse','manager','admin','brochettier']);
  if p_produit_ids is null or jsonb_typeof(p_produit_ids) <> 'array'
     or jsonb_array_length(p_produit_ids) = 0 then
    return null;
  end if;
  prm := public.sugg_parametres(v.restaurant_id);

  v_ids  := array(select jsonb_array_elements_text(p_produit_ids)::uuid);
  v_decl := v_ids[array_length(v_ids, 1)];

  if p_commande_id is not null and prm.ab_controle_percent > 0
     and ((hashtext(p_commande_id::text)::bigint % 100) + 100) % 100 < prm.ab_controle_percent then
    if not exists (select 1 from public.suggestion_evenements e
                   where e.commande_id = p_commande_id and e.type = 'controle') then
      insert into public.suggestion_evenements
        (restaurant_id, employe_id, produit_id, type, heure, dow, commande_id, produit_declencheur_id)
      values (v.restaurant_id, v.id, null, 'controle',
              extract(hour from now() at time zone 'Africa/Douala')::int,
              extract(dow  from now() at time zone 'Africa/Douala')::int,
              p_commande_id, v_decl);
    end if;
    return jsonb_build_object('controle', true);
  end if;

  v_heure   := extract(hour from now() at time zone 'Africa/Douala')::int;
  v_dow     := extract(dow  from now() at time zone 'Africa/Douala')::int;
  v_tranche := public.sugg_tranche(v_heure);
  v_weekend := public.sugg_weekend(v_dow, v_heure);

  select count(*) into v_charge_30
  from public.commandes c
  where c.restaurant_id = v.restaurant_id and c.created_at > now() - interval '30 minutes';

  select coalesce(avg(n), 0) into v_moy_30
  from (
    select date_trunc('hour', c.created_at) h, count(*) / 2.0 as n
    from public.commandes c
    where c.restaurant_id = v.restaurant_id
      and c.created_at > now() - interval '28 days'
      and c.statut <> 'annulee'
      and public.sugg_tranche(extract(hour from c.created_at at time zone 'Africa/Douala')::int) = v_tranche
      and public.sugg_weekend(extract(dow from c.created_at at time zone 'Africa/Douala')::int,
                              extract(hour from c.created_at at time zone 'Africa/Douala')::int) = v_weekend
    group by 1
  ) x;

  v_contexte := case
    when v_charge_30 >= greatest(5, v_moy_30 * 1.5) then 'pointe'
    when v_tranche in (3, 4) then 'soiree'
    when v_tranche = 1 and not v_weekend then 'midi_semaine'
    when v_charge_30 <= v_moy_30 * 0.5 then 'calme'
    else 'normal'
  end;

  select coalesce(sum(p.prix_vente_cfa), 0),
         bool_or(f.fam = 'plat'),
         bool_or(f.fam = 'boisson'),
         bool_or(f.fam in ('accompagnement','snack')),
         bool_or(f.fam = 'plat' and public.sugg_plat_complet(p.nom))
    into v_panier_total, v_a_plat, v_a_boisson, v_a_accomp, v_plat_complet
  from public.produits p
  join public.me_activites a on a.id = p.activite_id
  cross join lateral (select public.sugg_famille(a.nom, a.poste_preparation, p.nom, p.prix_vente_cfa) fam) f
  where p.id = any(v_ids);

  select p.nom, public.sugg_famille(a.nom, a.poste_preparation, p.nom, p.prix_vente_cfa)
    into v_decl_nom, v_decl_famille
  from public.produits p join public.me_activites a on a.id = p.activite_id
  where p.id = v_decl;

  select (coalesce((select count(*) from public.suggestion_attributions sa
                    where sa.restaurant_id = v.restaurant_id and sa.statut = 'creditee'
                      and sa.cree_le > now() - interval '60 days'), 0) + 1.0)
       / (coalesce((select count(*) from public.suggestion_evenements e
                    where e.restaurant_id = v.restaurant_id and e.type = 'affiche'
                      and e.created_at > now() - interval '60 days'), 0) + 5.0)
    into v_m;
  v_m := least(greatest(v_m, 0.05), 0.95);

  create temporary table if not exists tmp_sugg_cand (
    id uuid primary key, nom text, prix int, activite_id uuid, activite_nom text,
    image_url text, famille text, poste text, suivi_stock bool, stock int,
    cout numeric, marge numeric, has_regle bool,
    co numeric, slot numeric, p_pair numeric, nb_aff_pair int, nb_enc_pair int,
    refus_ctx int, boost_prio numeric, boost_pct numeric, boost_cfa int, boost_motif text,
    facteur_ctx numeric, score numeric, raison text
  ) on commit drop;
  truncate tmp_sugg_cand;

  insert into tmp_sugg_cand (id, nom, prix, activite_id, activite_nom, image_url, famille,
                             poste, suivi_stock, stock, cout, marge, has_regle)
  select p.id, p.nom, round(p.prix_vente_cfa)::int, a.id, a.nom, p.image_url,
         public.sugg_famille(a.nom, a.poste_preparation, p.nom, p.prix_vente_cfa),
         a.poste_preparation, coalesce(p.suivi_stock, false), coalesce(p.stock_actuel, 0),
         public.sugg_cout(p.prix_vente_cfa, p.prix_achat, prm.taux_cout_defaut_percent),
         p.prix_vente_cfa - public.sugg_cout(p.prix_vente_cfa, p.prix_achat, prm.taux_cout_defaut_percent),
         exists (select 1 from public.suggestion_regles r
                 where r.restaurant_id = v.restaurant_id and r.actif and r.produit_suggere_id = p.id)
  from public.produits p
  join public.me_activites a on a.id = p.activite_id
  where a.restaurant_id = v.restaurant_id
    and coalesce(p.en_vente, true)
    and not coalesce(p.archive, false)
    and coalesce(a.visible_service, true)
    and p.prix_vente_cfa > 0
    and p.id <> all(v_ids)
    and (not coalesce(p.suivi_stock, false) or coalesce(p.stock_actuel, 0) >= 2);

  update tmp_sugg_cand t set co = s.co
  from (
    select lc2.produit_id,
           sum(case when lc1.produit_id = v_decl then 2.0 else 1.0 end)
             / sqrt(greatest((select count(*) from public.lignes_commande l3
                              where l3.produit_id = lc2.produit_id), 1)) as co
    from public.lignes_commande lc1
    join public.lignes_commande lc2 on lc2.commande_id = lc1.commande_id
                                    and lc2.produit_id <> lc1.produit_id
    join public.commandes c on c.id = lc1.commande_id
    where lc1.produit_id = any(v_ids)
      and c.restaurant_id = v.restaurant_id and c.statut <> 'annulee'
      and c.created_at > now() - interval '90 days'
    group by lc2.produit_id
  ) s where s.produit_id = t.id;

  update tmp_sugg_cand t set slot = s.n
  from (
    select lc.produit_id, sum(lc.quantite)::numeric as n
    from public.lignes_commande lc
    join public.commandes c on c.id = lc.commande_id
    where c.restaurant_id = v.restaurant_id and c.statut <> 'annulee'
      and c.created_at > now() - interval '60 days'
      and public.sugg_tranche(extract(hour from c.created_at at time zone 'Africa/Douala')::int) = v_tranche
      and public.sugg_weekend(extract(dow from c.created_at at time zone 'Africa/Douala')::int,
                              extract(hour from c.created_at at time zone 'Africa/Douala')::int) = v_weekend
    group by lc.produit_id
  ) s where s.produit_id = t.id;

  update tmp_sugg_cand t set
    p_pair      = x.p_pair,
    nb_aff_pair = x.aff_p,
    nb_enc_pair = x.enc_p
  from (
    select c.id,
           aff_p, enc_p,
           (enc_p + 5 * p_slot) / (aff_p + 5.0) as p_pair
    from tmp_sugg_cand c
    cross join lateral (
      select
        count(*) filter (where e.type = 'affiche')                                       as aff_g,
        count(*) filter (where e.type = 'affiche' and public.sugg_tranche(e.heure) = v_tranche
                           and public.sugg_weekend(e.dow, e.heure) = v_weekend)          as aff_s,
        count(*) filter (where e.type = 'affiche' and e.produit_declencheur_id = v_decl) as aff_p
      from public.suggestion_evenements e
      where e.restaurant_id = v.restaurant_id and e.produit_id = c.id
        and e.created_at > now() - interval '60 days'
    ) ev
    cross join lateral (
      select
        count(*)                                                                          as enc_g,
        count(*) filter (where public.sugg_tranche(sa.heure) = v_tranche
                           and public.sugg_weekend(sa.dow, sa.heure) = v_weekend)         as enc_s,
        count(*) filter (where sa.produit_declencheur_id = v_decl)                        as enc_p
      from public.suggestion_attributions sa
      where sa.restaurant_id = v.restaurant_id and sa.produit_id = c.id
        and sa.statut = 'creditee'
        and sa.cree_le > now() - interval '60 days'
    ) en
    cross join lateral (select (en.enc_g + 5 * v_m) / (ev.aff_g + 5.0) as p_glob) g
    cross join lateral (select (en.enc_s + 5 * g.p_glob) / (ev.aff_s + 5.0) as p_slot) s
  ) x where x.id = t.id;

  update tmp_sugg_cand t set refus_ctx = r.n
  from (
    select e.produit_id, count(*)::int as n
    from public.suggestion_evenements e
    where e.restaurant_id = v.restaurant_id and e.type = 'refuse'
      and e.created_at > now() - interval '14 days'
      and (e.produit_declencheur_id = v_decl or public.sugg_tranche(e.heure) = v_tranche)
      and e.created_at > coalesce((
            select max(sa.cree_le) from public.suggestion_attributions sa
            where sa.restaurant_id = v.restaurant_id and sa.produit_id = e.produit_id
              and sa.statut <> 'annulee'
              and (sa.produit_declencheur_id = v_decl or public.sugg_tranche(sa.heure) = v_tranche)
          ), '-infinity'::timestamptz)
    group by e.produit_id
  ) r where r.produit_id = t.id;

  update tmp_sugg_cand t set
    boost_prio = b.priorite, boost_pct = b.bonus_percent, boost_cfa = b.bonus_cfa, boost_motif = b.motif
  from (select c.id, bb.* from tmp_sugg_cand c cross join lateral public.sugg_boost(v.restaurant_id, c.id) bb) b
  where b.id = t.id;

  update tmp_sugg_cand t set facteur_ctx =
      (case v_contexte
         when 'pointe'       then case when t.famille in ('boisson','accompagnement','snack','dessert') or t.poste = 'aucun' then 1.35
                                       when t.famille = 'plat' then 0.55 else 1.0 end
         when 'soiree'       then case when t.famille = 'plat' and (t.prix >= 4000
                                         or lower(t.nom) similar to '%(entier|pizza|compose|six|gros|partage)%') then 1.30
                                       when t.famille = 'boisson' then 1.10 else 1.0 end
         when 'midi_semaine' then case when t.famille in ('boisson','accompagnement') then 1.20
                                       when t.famille = 'plat' and t.prix >= 5000 then 0.75 else 1.0 end
         when 'calme'        then case when t.famille in ('plat','dessert') then 1.15 else 1.0 end
         else 1.0 end)
    * (case
         when v_a_plat and not v_a_boisson and t.famille = 'boisson' then 1.45
         when v_a_plat and not v_a_accomp and not v_plat_complet and t.famille = 'accompagnement' then 1.35
         when v_a_plat and t.famille = 'plat' and v_contexte <> 'soiree' then 0.55
         when not v_a_plat and v_a_boisson and t.famille in ('snack','accompagnement') then 1.30
         when t.famille = 'autre' then 0.50
         else 1.0 end)
    * (case
         when t.famille = v_decl_famille and t.famille in ('boisson','accompagnement','dessert') then 0.35
         when t.famille = v_decl_famille and t.famille = 'plat' and v_contexte <> 'soiree' then 0.60
         else 1.0 end)
  where true;  -- pg-safeupdate (PostgREST) refuse un UPDATE sans WHERE

  with mx as (
    select greatest(max(co), 0.0001) mco, greatest(max(slot), 0.0001) mslot,
           greatest(max(marge), 1) mmarge
    from tmp_sugg_cand
  )
  update tmp_sugg_cand t set score =
    (  30 * coalesce(t.co, 0)   / mx.mco
     + 20 * coalesce(t.slot, 0) / mx.mslot
     + 15 * greatest(t.marge, 0) / mx.mmarge
     + 10 * case when v_panier_total <= 0 then 0.5
                 when t.prix between v_panier_total * 0.15 and v_panier_total * 0.60 then 1.0
                 when t.prix < v_panier_total * 0.15 then t.prix / greatest(v_panier_total * 0.15, 1)
                 else (v_panier_total * 0.60) / greatest(t.prix, 1) end
     + 10 * case when t.suivi_stock and t.stock > 30 then 1.0 when t.suivi_stock and t.stock > 10 then 0.6 else 0.4 end
     + 15 * case when t.has_regle or coalesce(t.boost_prio, 0) > 0 then 1.0 else 0 end
    )
    * least(greatest(0.5 + 0.5 * coalesce(t.p_pair, v_m) / v_m, 0.4), 2.0)
    * power(0.65, coalesce(t.refus_ctx, 0))
    * coalesce(t.facteur_ctx, 1.0)
    * (1 + coalesce(t.boost_prio, 0))
  from mx
  where true;  -- pg-safeupdate (PostgREST) refuse un UPDATE sans WHERE

  delete from tmp_sugg_cand where coalesce(refus_ctx, 0) >= 4;

  if prm.combos_actifs and coalesce(v_a_plat, false)
     and (not coalesce(v_a_boisson, false)
          or (not coalesce(v_a_accomp, false) and not coalesce(v_plat_complet, false))) then
    with
    boisson as (
      select * from tmp_sugg_cand
      where famille = 'boisson' and not coalesce(v_a_boisson, false)
      order by score desc nulls last limit 1
    ),
    accomp as (
      select * from tmp_sugg_cand
      where famille = 'accompagnement'
        and not coalesce(v_a_accomp, false) and not coalesce(v_plat_complet, false)
      order by score desc nulls last limit 1
    ),
    items as (select * from accomp union all select * from boisson),
    agg as (
      select count(*) n,
             sum(prix) prix_total,
             sum(marge) marge_brute,
             0 remise,
             sum(coalesce(boost_cfa, 0)) boost_cfa,
             max(coalesce(boost_pct, 0)) boost_pct,
             jsonb_agg(jsonb_build_object(
               'produit_id', id::text, 'nom', nom, 'prix', prix, 'famille', famille,
               'activite_id', activite_id::text, 'activite_nom', activite_nom,
               'image_url', image_url, 'stock', case when suivi_stock then stock end
             ) order by case famille when 'accompagnement' then 0 else 1 end) items,
             avg(coalesce(p_pair, v_m)) p_conv
      from items
    ),
    calc as (
      select a.*,
             round((a.prix_total - a.remise) * (prm.combo_commission_percent + a.boost_pct) / 100.0)::int
               + a.boost_cfa as commission_brute
      from agg a
    )
    select case
      when c.n >= 1 and (c.marge_brute - c.remise - prm.marge_min_cfa) > 0 then
        jsonb_build_object(
          'items',           c.items,
          'type',            case when c.n >= 2 then 'repas_complet' else 'duo' end,
          'prix_total',      c.prix_total,
          'remise_cfa',      c.remise,
          'prix_combo',      c.prix_total - c.remise,
          'commission_cfa',  greatest(0, least(c.commission_brute,
                                 floor(c.marge_brute - c.remise - prm.marge_min_cfa)::int)),
          'marge_nette_cfa', floor(c.marge_brute - c.remise
                                   - greatest(0, least(c.commission_brute,
                                       floor(c.marge_brute - c.remise - prm.marge_min_cfa)::int)))::int,
          'taux_conversion_percent', round(c.p_conv * 100)::int
        )
      end
    into v_combo
    from calc c;
  end if;

  select jsonb_build_object(
           'id', t.id, 'regle_id', r.id::text, 'libelle', nullif(r.libelle, ''),
           'commission_cfa',
             greatest(0, least(
               (case when r.commission_montant_cfa > 0 then r.commission_montant_cfa
                     else round(t.prix * r.commission_percent / 100.0)::int end)
               + round(t.prix * coalesce(t.boost_pct, 0) / 100.0)::int + coalesce(t.boost_cfa, 0),
               floor(t.marge - prm.marge_min_cfa)::int)),
           'commission_percent', r.commission_percent)
    into v_regle
  from public.suggestion_regles r
  join tmp_sugg_cand t on t.id = r.produit_suggere_id
  where r.restaurant_id = v.restaurant_id and r.actif
    and (r.produit_declencheur_id = any(v_ids)
         or r.activite_declencheur_id in (select p2.activite_id from public.produits p2 where p2.id = any(v_ids)))
  order by r.priorite desc,
           (r.produit_declencheur_id = v_decl) desc nulls last,
           t.score desc nulls last
  limit 1;

  select jsonb_build_object(
    'produit', jsonb_build_object(
      'id', t.id::text, 'nom', t.nom, 'prix', t.prix,
      'activite_id', t.activite_id::text, 'activite_nom', t.activite_nom,
      'image_url', t.image_url),
    'famille', t.famille,
    'raison_label', coalesce(
      case when v_combo is null and v_regle is not null and (v_regle->>'id')::uuid = t.id
           then v_regle->>'libelle' end,
      case
        when v_combo is not null then
          case when v_combo->>'type' = 'repas_complet' then 'Menu complet suggéré' else 'Duo gagnant' end
        when t.boost_motif = 'nouveau' then 'Nouveauté à faire découvrir'
        when t.boost_motif = 'destockage' then 'Offre du moment'
        when coalesce(t.nb_enc_pair, 0) >= 3 then 'Les clients disent souvent oui'
        when v_contexte = 'pointe' and t.famille in ('boisson','accompagnement','snack') then 'Rapide à servir • heure de pointe'
        when v_contexte = 'soiree' and t.famille = 'plat' and t.prix >= 4000 then 'Idéal à partager ce soir'
        when v_contexte = 'soiree' and t.famille = 'plat' then 'Parfait pour ce soir'
        when coalesce(t.co, 0) > 0 then 'Souvent commandé ensemble'
        when coalesce(t.slot, 0) > 0 then 'Populaire à cette heure'
        else 'Complément idéal'
      end),
    'source', case when v_combo is not null then 'combo'
                   when v_regle is not null and (v_regle->>'id')::uuid = t.id then 'regle'
                   else 'intelligent' end,
    'regle_id', case when v_regle is not null and (v_regle->>'id')::uuid = t.id then v_regle->>'regle_id' end,
    'commission_percent', case when v_regle is not null and (v_regle->>'id')::uuid = t.id
                               then (v_regle->>'commission_percent')::numeric
                               when v_combo is not null then prm.combo_commission_percent
                               else prm.commission_defaut_percent + coalesce(t.boost_pct, 0) end,
    'commission_montant_cfa', case
        when v_combo is not null then (v_combo->>'commission_cfa')::int
        when v_regle is not null and (v_regle->>'id')::uuid = t.id then (v_regle->>'commission_cfa')::int
        else greatest(0, least(
               round(t.prix * (prm.commission_defaut_percent + coalesce(t.boost_pct, 0)) / 100.0)::int
                 + coalesce(t.boost_cfa, 0),
               floor(t.marge - prm.marge_min_cfa)::int)) end,
    'declencheur_id', v_decl::text,
    'declencheur_nom', v_decl_nom,
    'declencheur_famille', v_decl_famille,
    'contexte', v_contexte,
    'taux_conversion_percent', round(coalesce(t.p_pair, v_m) * 100)::int,
    'boost_motif', t.boost_motif,
    'combo', v_combo,
    'combo_item', case when v_combo is not null and jsonb_array_length(v_combo->'items') >= 2 then
                    jsonb_build_object('produit_id', v_combo->'items'->1->>'produit_id',
                                       'nom', v_combo->'items'->1->>'nom',
                                       'prix', (v_combo->'items'->1->>'prix')::int) end
  )
  into v_best
  from tmp_sugg_cand t
  where (v_combo is not null and t.id = (v_combo->'items'->0->>'produit_id')::uuid)
     or (v_combo is null and v_regle is not null and t.id = (v_regle->>'id')::uuid)
     or (v_combo is null and v_regle is null)
  order by t.score desc nulls last, t.marge desc
  limit 1;

  return v_best;
end;
$fn$;

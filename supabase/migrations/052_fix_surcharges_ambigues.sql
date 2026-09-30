-- 052 - Correctif : supprimer toutes les surcharges ambiguës créées par migration 047
-- Les migrations 004/023/040 avaient créé tableau_bord_jour() sans paramètre.
-- La migration 043/044 avait créé stats_financieres_periodes() sans paramètre.
-- La migration 046 avait créé tendances_30j() sans paramètre.
-- Migration 047 a recréé ces fonctions avec p_restaurant_id uuid DEFAULT NULL.
-- PostgreSQL refuse de choisir quand les deux coexistent → on supprime les vieilles.

drop function if exists public.tableau_bord_jour();
drop function if exists public.stats_financieres_periodes();
drop function if exists public.tendances_30j();

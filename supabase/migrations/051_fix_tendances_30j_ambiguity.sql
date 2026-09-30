-- 051 - Correctif : conflit de surcharge sur tendances_30j
-- La migration 046 a créé tendances_30j() sans paramètre.
-- La migration 047 a créé tendances_30j(p_restaurant_id uuid DEFAULT NULL).
-- PostgreSQL ne peut pas choisir quand l'appel RPC arrive sans argument nommé.
-- Solution : supprimer l'ancienne signature, ne garder que la nouvelle.

drop function if exists public.tendances_30j();

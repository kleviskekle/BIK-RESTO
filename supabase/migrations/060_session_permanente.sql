-- Migration 060 : sessions employés permanentes (pas d'expiration automatique)
--
-- Avant : duree_session_employe() = 12 heures → déconnexion forcée chaque nuit.
-- Après : intervalle de 36 500 jours (~100 ans) = session active jusqu'à
--         déconnexion explicite via deconnexion_employe().

create or replace function public.duree_session_employe()
returns interval
language sql
immutable
as $fn$ select interval '36500 days' $fn$;

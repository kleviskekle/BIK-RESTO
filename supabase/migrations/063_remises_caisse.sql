-- ─────────────────────────────────────────────────────────────────────────────
-- Migration 063 — Table dédiée remises_caisse + RPCs corrigés + vue Manager
-- ─────────────────────────────────────────────────────────────────────────────
-- Notes :
--   • serveuse_id / manager_id sans FK (auth.uid(), pas de table employes publique)
--   • total absent de commandes → passé en paramètre p_montant depuis Flutter
--   • exiger_employe() absent → guard auth.uid() IS NULL
-- ─────────────────────────────────────────────────────────────────────────────

-- ─── 1. Table ────────────────────────────────────────────────────────────────

DROP TABLE IF EXISTS remises_caisse;

CREATE TABLE remises_caisse (
  id            uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  restaurant_id uuid        NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
  commande_id   uuid        NOT NULL REFERENCES commandes(id)   ON DELETE CASCADE,
  serveuse_id   uuid        NOT NULL,
  serveuse_nom  text        NOT NULL,
  montant       integer     NOT NULL,
  mode_paiement text,
  statut        text        NOT NULL DEFAULT 'en_attente'
                CHECK (statut IN ('en_attente', 'accepte', 'refuse')),
  created_at    timestamptz NOT NULL DEFAULT now(),
  validated_at  timestamptz,
  manager_id    uuid,
  UNIQUE (commande_id)
);

CREATE INDEX IF NOT EXISTS idx_remises_caisse_restaurant
  ON remises_caisse (restaurant_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_remises_caisse_en_attente
  ON remises_caisse (restaurant_id)
  WHERE statut = 'en_attente';

-- ─── 2. RLS ──────────────────────────────────────────────────────────────────

ALTER TABLE remises_caisse ENABLE ROW LEVEL SECURITY;

DO $$ BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE tablename = 'remises_caisse' AND policyname = 'remises_caisse_employe'
  ) THEN
    CREATE POLICY remises_caisse_employe ON remises_caisse
      USING (restaurant_id = restaurant_courant());
  END IF;
END $$;

-- ─── 3. demander_remise_caisse ────────────────────────────────────────────────

CREATE OR REPLACE FUNCTION demander_remise_caisse(p_commande_id uuid, p_montant integer)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER AS $$
DECLARE
  v_user_id  uuid := auth.uid();
  v_nom      text;
  v_mode     text;
  v_resto_id uuid;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Non authentifié';
  END IF;

  SELECT trim(
    coalesce(raw_user_meta_data->>'prenom', raw_user_meta_data->>'first_name', '') || ' ' ||
    coalesce(raw_user_meta_data->>'nom',    raw_user_meta_data->>'last_name',  '')
  )
  INTO v_nom
  FROM auth.users WHERE id = v_user_id;

  IF v_nom IS NULL OR trim(v_nom) = '' THEN
    SELECT coalesce(
      raw_user_meta_data->>'full_name',
      raw_user_meta_data->>'name',
      email
    )
    INTO v_nom
    FROM auth.users WHERE id = v_user_id;
  END IF;

  v_nom := coalesce(trim(v_nom), 'Serveuse');

  SELECT c.mode_paiement, c.restaurant_id
    INTO v_mode, v_resto_id
    FROM commandes c
   WHERE c.id = p_commande_id;

  IF v_resto_id IS NULL THEN
    RAISE EXCEPTION 'Commande introuvable';
  END IF;

  INSERT INTO remises_caisse
    (commande_id, restaurant_id, serveuse_id, serveuse_nom, montant, mode_paiement, statut)
  VALUES
    (p_commande_id, v_resto_id, v_user_id, v_nom, p_montant, v_mode, 'en_attente')
  ON CONFLICT (commande_id) DO UPDATE
    SET statut        = 'en_attente',
        serveuse_id   = EXCLUDED.serveuse_id,
        serveuse_nom  = EXCLUDED.serveuse_nom,
        montant       = EXCLUDED.montant,
        mode_paiement = EXCLUDED.mode_paiement,
        created_at    = now(),
        validated_at  = null,
        manager_id    = null;

  UPDATE commandes
     SET remise_caisse_statut = 'en_attente',
         remise_caisse_le     = now()
   WHERE id = p_commande_id;
END;
$$;

-- ─── 4. valider_remise_caisse ────────────────────────────────────────────────

CREATE OR REPLACE FUNCTION valider_remise_caisse(p_commande_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v public.utilisateurs%rowtype;
BEGIN
  v := public.exiger_employe(array['manager', 'admin']);

  UPDATE remises_caisse
     SET statut = 'accepte', validated_at = now(), manager_id = v.id
   WHERE commande_id = p_commande_id AND statut = 'en_attente';

  UPDATE commandes
     SET remise_caisse_statut     = 'validee',
         remise_caisse_manager_id = v.id
   WHERE id = p_commande_id
     AND coalesce(remise_caisse_statut, '') != 'validee';
END;
$$;

-- ─── 5. refuser_remise_caisse ────────────────────────────────────────────────

CREATE OR REPLACE FUNCTION refuser_remise_caisse(p_commande_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v public.utilisateurs%rowtype;
BEGIN
  v := public.exiger_employe(array['manager', 'admin']);

  UPDATE remises_caisse
     SET statut = 'refuse', validated_at = now(), manager_id = v.id
   WHERE commande_id = p_commande_id AND statut = 'en_attente';

  UPDATE commandes
     SET remise_caisse_statut     = 'refusee',
         remise_caisse_manager_id = v.id
   WHERE id = p_commande_id
     AND coalesce(remise_caisse_statut, '') != 'refusee';
END;
$$;

-- ─── 6. liste_remises_caisse — vue Manager ────────────────────────────────────

CREATE OR REPLACE FUNCTION liste_remises_caisse()
RETURNS TABLE (
  id uuid, commande_id uuid, numero integer, serveuse_nom text,
  montant integer, mode_paiement text, statut text,
  created_at timestamptz, validated_at timestamptz
) LANGUAGE plpgsql SECURITY DEFINER AS $$
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Non authentifié'; END IF;
  RETURN QUERY
  SELECT r.id, r.commande_id, c.numero, r.serveuse_nom, r.montant,
         r.mode_paiement, r.statut, r.created_at, r.validated_at
    FROM remises_caisse r
    JOIN commandes      c ON c.id = r.commande_id
   WHERE r.restaurant_id = restaurant_courant()
   ORDER BY r.created_at DESC
   LIMIT 200;
END;
$$;

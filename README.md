# BIK Resto

*Business Intelligence By Klevis*

Gestion multi-restaurants et multi-activités (FCFA) — Flutter + Supabase.

Une seule application, 4 interfaces. L'interface ouverte dépend du **rôle** de l'employé qui se connecte par code PIN :

| Rôle (`utilisateurs.role`) | Interface | Vend | Reçoit en préparation |
|---|---|---|---|
| `serveuse` | Prise de commande (mobile) | Fast-Food, Bar, Glacier, Brochettes | — |
| `cuisinier`, poste `cuisine` | Écran de préparation (tablette) | — | Fast-Food uniquement |
| `cuisinier`, poste `bar` | Écran de préparation | — | Bar uniquement |
| `brochettier` | Écran de préparation + vente au grill (avec sa caisse) | Brochettes uniquement | Brochettes uniquement |
| `manager` | Tableau de bord (+ bilan Brochettes), commandes, caisses, catalogue, personnel (web) + vente au comptoir | Toutes les catégories | consultation de tous les postes |
| `admin` | Performance, prévisions, charges, épargne (tous établissements) + accès à toutes les interfaces | Toutes | tous |

Les catégories et postes sont configurés en base (`me_activites.poste_preparation`, `me_activites.visible_service`, `utilisateurs.poste`) et **appliqués par le serveur**.

## Mise en route

### 1. Installer Flutter (≥ 3.27)
https://docs.flutter.dev/get-started/install/windows

### 2. Dépendances
```powershell
flutter pub get
```

### 3. Préparer Supabase
1. **Authentication > Sign In / Providers** : activer **Allow anonymous sign-ins**.
2. **SQL Editor** : exécuter dans l'ordre les scripts de `supabase/migrations/` :

   | Script | Contenu |
   |---|---|
   | `001_auth_code_pin.sql` | PIN hachés en bcrypt, sessions employé (12 h), 5 essais puis blocage 5 min |
   | `002_prise_commande.sql` | Carte, création de commande (prix et stock calculés par le serveur) |
   | `003_cuisine_kds.sql` | Écran de préparation, lecture des commandes (RLS), temps réel |
   | `004_manager.sql` | Tableau de bord, encaissement, modification, annulation, clôture de caisse |
   | `005_postes_et_categories.sql` | Postes de préparation et catégories vendables par rôle |
   | `006_brochettier_catalogue.sql` | Rôle brochettier, catalogue (création / modification / suppression d'articles), personnel, bilan d'un poste |
   | `007_vente_brochettier.sql` | Vente et caisse du brochettier (Brochettes uniquement) |
   | `008_correctif_bilan.sql` | Bilan d'un poste : les articles archivés dans la journée restent listés |
   | `009_admin.sql` | Admin : performance des activités, prévisions, charges, plan d'épargne (tous établissements) |
   | `010_ventes_serveuse.sql` | Compteur « Mes ventes du jour » (encaissement par commande) et totaux vendus / encaissés par caisse |
   | `011_recuperation.sql` | Statut `recuperee`, horodatages `prete_le` / `recuperee_le`, confirmation par glissement, réactivité du service |
   | `012_encaissement_recuperation.sql` | Poste `glacier` ; le glissement de récupération vaut encaissement (mode choisi, espèces par défaut) ; synthèse encaissé / à encaisser par serveuse |
   | `013_brochettes_en_salle.sql` | Les serveuses peuvent vendre les Brochettes (même circuit que les autres postes) |
   | `014_historique_kds.sql` | Heure de fin de préparation par article, historique du jour de l'écran de préparation (lecture seule) |
   | `015_images_produits.sql` | Colonne `produits.image_url`, stockage Supabase « produits » (dépôt réservé au manager), image dans la carte et le catalogue |
   | `016_emetteur_kds.sql` | Rôle de l'émetteur de la commande sur l'écran de préparation (accusé de réception : « Émise par Fatou (Manager) ») |
   | `017_connexion_telephone.sql` | **Connexion par téléphone + PIN** (plus de liste des profils), anti force brute par compte et par appareil ; **gestion des utilisateurs** (création, modification, réinitialisation du PIN, désactivation) |
   | `018_telephone_8_chiffres.sql` | Numéros de téléphone à 8 chiffres exactement ; comptes de démo 70000001 à 70000007 |
   | `019_vente_directe_brochettier.sql` | Vente saisie par le brochettier = **vente directe** : enregistrée payée tout de suite (espèces ou mobile money), sans passage en préparation ni sonnerie ; commandes des serveuses : cycle normal |
   | `020_kds_lecture_seule_manager.sql` | Écran de préparation : manager / admin en **lecture seule** (statuts réservés aux postes), prix des lignes et total des commandes |
   | `021_routage_categories.sql` | Seuls **Fast-Food** (cuisine) et **Brochettes** (brochettier) vont en préparation ; Bar, Glacier… = vente directe au comptoir (commande sans article à préparer : payée tout de suite) |
   | `022_analyses.sql` | Module **Analyses** (manager / admin) : tops produits (global et par activité), performance du personnel, heures de pointe, modes de règlement, annulations (motif, responsable), panier moyen par zone ; responsable et heure des annulations |
   | `023_arrete_caisse.sql` | Encaissement par la personne qui perçoit les fonds (serveuse, brochettier : leurs commandes) ; **arrêté de caisse** par agent (théorique espèces / Mobile Money, comptage, écarts), clôture de la période, historique ; tableau de bord remis à zéro après clôture |
   | `024_detail_commande_admin.sql` | Détail de commande en lecture seule (routage par article, rôle de l'émetteur) ; **annulation réservée à l'admin** |
   | `025_appels_equipes.sql` | **Appels & Équipes** : appel d'un collègue avec message, temps réel, accusé « J'ai vu / J'arrive », 10 s entre deux appels vers la même personne |
   | `026_emporter_immediat_sur_place_differe.sql` | **À emporter** : encaissé au retrait (glissement) ; **Sur place** : le glissement confirme la récupération, l'argent est récupéré à table plus tard (« Récupérer l'argent 💰 ») |
   | `027_gamification.sql` | **Gamification** : objectifs de CA jour / semaine (barre visible par tous), challenge des ventes additionnelles (catégories ciblées), classement semaine / mois (🥇🥈🥉, « Serveuse du mois 🌟 »), primes du mois suggérées puis ajustées et validées par le manager (écran Caisses) |
   | `028_optimisation_free_tier.sql` | **Free Tier** : appels de plus de 24 h supprimés automatiquement ; temps réel en *Broadcast from Database* sur canaux privés `bik:<restaurant>:<table>` avec message minimal `{id, op, champs}` (noms des champs modifiés, aucune valeur) ; `commandes` / `appels` retirées de la publication `postgres_changes` |

   Chaque script est relançable sans risque et s'exécute en tout-ou-rien.
3. Données de démonstration (facultatif) : `supabase/seed_demo.sql` puis `supabase/seed_demo_produits.sql`.

⚠ Après la migration 001, `code_pin` n'est plus lisible via l'API : toute requête sur `utilisateurs` doit lister ses colonnes (`select('id, nom, role')`, jamais `*`). Un PIN se saisit en clair (`update utilisateurs set code_pin = '1234' ...`), un trigger le hache.

### 4. Lancer
```powershell
flutter run -d edge          # web (manager / admin)
flutter run -d <appareil>    # mobile / tablette
flutter test
```

Pour cibler un autre projet Supabase :
`--dart-define=SUPABASE_URL=https://xxx.supabase.co --dart-define=SUPABASE_ANON_KEY=sb_publishable_...`

### Télécharger ou installer l’application mobile

Sur l’écran de connexion web, **Installer l’application** propose l’installation PWA du navigateur. Sur Android, **Télécharger l’APK Android** récupère l’application native. Sur iPhone/iPad, utiliser Safari → Partager → Ajouter à l’écran d’accueil.

Pour préparer le site et l’APK à publier sur Vercel :
```powershell
.\scripts\build_web_release.ps1
vercel deploy build\web --prod
```

La version APK est signée avec la clé de publication locale décrite dans `android/app/build.gradle.kts` : `~/.android/bik-resto-release.p12`, avec ses paramètres dans `~/.android/bik-resto-signing.properties`. Sauvegarder la clé et ses paramètres dans un emplacement chiffré et sûr ; sans cette même clé, Android refusera les mises à jour de l’APK installé. Ne jamais committer ni partager ces fichiers.

### APK construit par GitHub (sans PC)
Le workflow `.github/workflows/android-apk.yml` construit l'APK à chaque push sur `main` (code de l'appli modifié) et à la demande (onglet **Actions → APK Android → Run workflow**). Sur `main`, l'APK est publié dans une Release ; le dernier est toujours à :
`https://github.com/kleviskekle/bik-resto/releases/latest/download/bik-resto.apk`

Pour qu'il soit signé avec la même clé que les APK déjà installés, ajouter une seule fois ces 4 secrets dans **Settings → Secrets and variables → Actions → New repository secret** :

| Secret | Valeur |
|---|---|
| `BIK_KEYSTORE_BASE64` | le fichier `~/.android/bik-resto-release.p12` en base64 (PowerShell : `[Convert]::ToBase64String([IO.File]::ReadAllBytes("$env:USERPROFILE\.android\bik-resto-release.p12")) \| Set-Clipboard`) |
| `BIK_KEYSTORE_PASSWORD` | `storePassword` de `~/.android/bik-resto-signing.properties` |
| `BIK_KEY_ALIAS` | `keyAlias` du même fichier |
| `BIK_KEY_PASSWORD` | `keyPassword` du même fichier |

Sans ces secrets, le workflow compile quand même l'appli avec une clé jetable (pour vérifier le code) mais ne publie rien. Penser à monter `version:` dans `pubspec.yaml` à chaque nouvelle version.

### Connexion
Écran unique : **numéro de téléphone (8 chiffres) + code PIN (4 à 6 chiffres)**, vérifiés par le serveur (`connexion_telephone`), qui renvoie le rôle et l'établissement du compte. Aucune liste d'employés n'est exposée. Numéro inconnu ou PIN faux : même message. Blocage : 5 échecs sur un compte (5 min), 10 échecs depuis un appareil (15 min).

Les comptes se gèrent dans **Manager → Utilisateurs** (et depuis l'admin, bouton « Gestion des utilisateurs ») : créer (prénom, nom, rôle, téléphone, PIN initial), modifier, réinitialiser le PIN (déconnecte l'employé et débloque son compte), désactiver / réactiver. Le manager gère les serveuses, cuisiniers et brochettiers ; l'admin gère tous les comptes. Personne ne peut modifier ou désactiver son propre compte depuis cet écran.

### Comptes de démonstration (établissement « Maquis Demo »)
| Employé | Rôle | Téléphone | PIN |
|---|---|---|---|
| Awa Serveuse | serveuse | 70000001 | 1111 |
| Koffi Cuisine | cuisinier (poste cuisine) | 70000002 | 2222 |
| Fatou Manager | manager | 70000003 | 3333 |
| Ibrahim Admin | admin | 70000004 | 4444 |
| Moussa Bar | cuisinier (poste bar) | 70000005 | 5555 |
| Seydou Brochettier | brochettier | 70000006 | 6666 |
| Mariam Glacier | cuisinier (poste glacier) | 70000007 | 7777 |

À supprimer ou modifier avant la mise en production (numéros et PIN).

## Règles métier
- **Commande** : l'application n'envoie que produits et quantités ; prix, total, stock et numéro du jour sont calculés par le serveur. Un renvoi après coupure réseau ne crée pas de doublon.
- **Articles sans préparation** (Glacier, Mini-Market) : créés déjà prêts ; une vente qui n'en contient que ceux-là passe directement à « servie ».
- **Encaissement** : possible avant le service (fast-food) ; la commande reste en cuisine et passe à « payée » une fois servie. Une commande encaissée n'est plus modifiable ni annulable.
- **Annulation** : motif obligatoire, articles suivis en stock remis en stock.
- **Catalogue** (manager) : création, modification et suppression d'articles dans toutes les catégories. Un article déjà vendu est **archivé** au lieu d'être supprimé (la clé étrangère `lignes_commande → produits` est en `ON DELETE CASCADE` : une vraie suppression effacerait des lignes de commandes passées).
- **Émojis produits** : dans le formulaire article, le nom est analysé en temps réel (`lib/core/utils/emojis_produits.dart`, mots-clés → émojis, repli sur la catégorie) ; suggestions cliquables, bouton émoji dans le champ, position début / fin, commutateur « Ajouter automatiquement l'émoji au nom du produit ». L'émoji est enregistré **dans le nom** : il apparaît partout (carte, prise de commande, tickets cuisine, caisse, historique) sans migration ; les listes sont triées en ignorant l'émoji.
- **Bilan Brochettes** (tableau de bord manager) : vendu et encaissé du jour, volume et montant par article, stock (alerte sous 5 unités).
- **Ventes de la serveuse** : chaque commande est liée à son employé (`commandes.cree_par_id`) et à sa caisse (`session_caisse_id`). Son écran affiche « Mes ventes du jour » (hors annulations) et la part encaissée, mis à jour en temps réel ; le manager voit, par caisse, total vendu, encaissé, espèces / carte / mobile money.
- **Caisse d'une serveuse** : ouverte à sa première commande. À la clôture, théorique = commandes encaissées en espèces ; le manager saisit les espèces comptées, l'écart est enregistré. Clôture refusée tant qu'une commande n'est ni encaissée ni annulée.
- **Journée** : comptée en heure UTC (numéros de commande, tableaux de bord, prévisions).
- **Admin** : vue consolidée de tous les établissements ou d'un seul.
  - Performance : CA vendu (hors annulations) par activité, évolution vs période précédente, charges affectées, marge.
  - Prévisions : moyenne des 4 derniers mêmes jours de la semaine (sinon moyenne journalière sur 28 jours) ; échéance = prochain 5 du mois.
  - Épargne (calcul, sans IA externe) : ventes prévues jusqu'au 5 − charges non payées dues d'ici là − achats de stock estimés (moyenne 30 jours) − réserve de 10 %, multiplié par le taux choisi.

## Alertes en temps réel
Déclenchées par les abonnements Supabase Realtime (`postgres_changes` sur `commandes`) ; l'application compare le statut de chaque commande à celui qu'elle connaissait (`DetecteurTransitions`, `lib/shared/domain/alertes_commandes.dart`), ce qui rattrape aussi les changements manqués pendant une coupure réseau.

| Événement | Serveuse (ses commandes) | Manager |
|---|---|---|
| La cuisine clique « Démarrer la cuisson » | bandeau en haut + bip | — |
| La cuisine clique « Prête » | **écran de récupération bloquant** : carillon doux + vibration **en boucle**, compteur « Commande x sur N » | sonnerie + vibration + bandeau « prête, en attente de service » (bouton « Voir ») |
| La serveuse glisse « Glisser pour confirmer la récupération » | statut `recuperee` (horodaté) + encaissement (Espèces / Mobile Money), commande suivante ; écran libéré et son coupé après la dernière | délai prête → récupérée dans « Réactivité du service » |
| Nouvelle commande (poste de préparation) | — | **accusé de réception bloquant** côté poste : cloche de cuisine + vibration en boucle jusqu'à « Accepter la commande », compteur « x sur N — n à accepter » |

Sons : `assets/sons/cloche_cuisine.wav` (postes de préparation), `carillon_pret.wav` (vendeurs), `bip.wav`, `sonnerie.wav` (paquet `audioplayers`) ; vibration : paquet `vibration`. Sur navigateur, le son n'est autorisé qu'après une première interaction avec la page (saisie du PIN).

### Android : application en arrière-plan, autre application, écran verrouillé
- `VeilleService` (service au premier plan, `specialUse`) garde la réception active tant qu'un employé cuisine / brochettier / serveuse est connecté.
- `VeilleCommandes` (`lib/core/notifications/veille_commandes.dart`) interroge le serveur à chaque événement temps réel (et toutes les 15 s) quand l'application n'est pas affichée ; toute nouvelle commande à traiter déclenche `alerter` (canal `resto_manager/alerte_systeme`, `MainActivity.kt`) : écran allumé, `setShowWhenLocked` / `setTurnScreenOn`, notification plein écran qui sonne en boucle (`FLAG_INSISTENT`, sons dans `res/raw`), retour au premier plan si « Afficher par-dessus les autres applications » est accordé.
- Au premier démarrage, une fenêtre propose d'activer : notifications, superposition, notifications plein écran, pas de restriction de batterie.
- Limite : si l'application est **fermée** (balayée des applications récentes) ou arrêtée par le système, plus rien ne tourne sur l'appareil ; il faudrait des notifications push serveur (Firebase Cloud Messaging + fonction Supabase), qui demandent un projet Firebase.

## Identité visuelle par poste
Définie dans `lib/core/theme/app_theme.dart` (`Ambiance`, appliquée par `AmbianceRole`) :
- **Serveuse / vente** : chaleureux et lumineux (crème, pêche, ambre).
- **Cuisine** : sombre à fort contraste (#121212, blanc / jaune), chronomètre vert → orange (10 min) → rouge (20 min) avec icône et libellé.
- **Brochettier** : rouge brique / anthracite / ambre, synthèse des pièces à cuire par article.
- **Manager / admin** : tableau de bord exécutif (bleu nuit, ardoise, blanc).

Couleurs des catégories (`couleurs_categories.dart`, validées pour le daltonisme et le contraste, toutes paires) : Bar #0284C7, Brochettes #991B1B, Fast-Food #EA580C, Glacier #7C3AED (fond menthe), Mini-Market #DB2777. Le nom de la catégorie est toujours affiché à côté de la couleur.

## Architecture (Clean Architecture, par fonctionnalité)

```
lib/
├── main.dart                   # Init Supabase + SharedPreferences
├── app.dart                    # MaterialApp.router
├── core/
│   ├── config/                 # Supabase, constantes
│   ├── di/providers.dart       # Injection des dépendances (Riverpod)
│   ├── errors/                 # Failures + conversion des erreurs Supabase
│   ├── realtime/               # Abonnement temps réel aux commandes
│   ├── router/app_router.dart  # Routes + redirection selon session et rôle
│   ├── theme/
│   └── utils/fcfa.dart         # 12 500 FCFA
├── shared/
│   ├── domain/                 # Types communs (type/statut de commande, mode de paiement)
│   └── widgets/                # Squelette des interfaces, exécution d'actions
└── features/
    ├── auth/                   # ✅ Connexion PIN
    ├── serveuse/               # ✅ Prise de commande, suivi « Mes commandes »
    ├── cuisine/                # ✅ Écran de préparation temps réel, par poste
    ├── manager/                # ✅ Tableau de bord, commandes, caisses, catalogue, personnel
    └── admin/                  # ✅ Performance, prévisions, charges, plan d'épargne
```

Chaque fonctionnalité : `domain/` (entités, contrats) ← `data/` (Supabase) ; `presentation/` (Riverpod, pages, widgets) dépend du domaine.

Toutes les écritures passent par des fonctions SQL `SECURITY DEFINER` qui vérifient l'employé connecté (`sessions_employes`) et son rôle. Seule la lecture de `commandes` est ouverte par RLS (nécessaire au temps réel).

## Points ouverts
- **Enrôlement des appareils** : toute personne qui a l'app peut lister les établissements et les noms des employés. Prévoir un code d'activation saisi par le manager.
- Le changement d'établissement depuis l'écran PIN n'est pas protégé par un PIN manager.

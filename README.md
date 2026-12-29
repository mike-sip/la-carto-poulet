<p align="center"><img src="design/logo.svg" alt="La Carto'Poulet" width="320"></p>

App iPhone qui recense les restos spécialisés dans le poulet en France, métropole et outre-mer : une carte, des notes en pilons (1 à 5) et des commentaires.

- Carte des restos autour de soi, consultable sans compte
- Fiche resto : adresse, type, moyenne, nombre d'avis, commentaires, itinéraire dans Plans
- Connexion avec Apple ou par code reçu par email, sans mot de passe
- Une note par resto, modifiable et supprimable
- Signaler un commentaire (masqué automatiquement à 3 signalements), bloquer un utilisateur
- Suppression du compte et de toutes ses données depuis l'app

Le cahier des charges complet est dans [SPEC.md](SPEC.md), le suivi des tâches dans [tasks/todo.md](tasks/todo.md), la modération des commentaires dans [supabase/MODERATION.md](supabase/MODERATION.md).

## Stack

- **App :** SwiftUI + MapKit, iOS 17+, iPhone uniquement. Le projet Xcode est généré par [XcodeGen](https://github.com/yonaskolb/XcodeGen) depuis `project.yml`. La seule dépendance est [supabase-swift](https://github.com/supabase/supabase-swift).
- **Backend :** [Supabase](https://supabase.com) (Postgres + PostGIS, Auth, row-level security). Les migrations sont dans `supabase/migrations/`.
- **Données :** les restos viennent d'OpenStreetMap et sont importés par `scripts/import_osm.py`.

## Lancer en local

Prérequis : Xcode, `xcodegen`, Docker et la [CLI Supabase](https://supabase.com/docs/guides/cli).

```sh
supabase start                               # Postgres + Auth locaux ; affiche les clés
cp Config.xcconfig.example Config.xcconfig   # puis colle l'URL et la clé anon (jamais la service_role)
xcodegen generate
open LaCartoPoulet.xcodeproj
```

Pour importer les restos (le script a besoin de la clé `service_role`, à ne passer qu'en variable d'environnement) :

```sh
SUPABASE_URL=http://127.0.0.1:54321 SUPABASE_SERVICE_KEY=... python3 scripts/import_osm.py
```

Les réponses Overpass sont gardées en cache dans `data/osm/`, un fichier par région de métropole et par territoire d'outre-mer. `--refresh` les retélécharge. `--dry-run` télécharge et affiche les nombres par zone sans rien écrire (pas besoin de clé). Relancer le script ne crée pas de doublons.

Les codes de connexion envoyés en local s'affichent dans Mailpit : http://127.0.0.1:54324.

## La boucle d'amélioration

`make loop` cherche une amélioration (UI/UX, existant ou nouvelle feature), la code dans un dossier à part, la vérifie et ouvre une PR. Il faut `claude` et `gh` connectés sur le Mac. Conception : [tasks/loop-design.md](tasks/loop-design.md).

```sh
make loop-dry      # affiche les idées, ne code rien
make loop          # un passage complet, 90 minutes maximum
make loop-status   # PR en attente, journal, idées à décider
make loop-on       # un passage chaque nuit à 2 h ; make loop-off pour couper
```

Commente une PR pour demander un changement : le passage suivant s'en occupe. Ferme-la en disant pourquoi pour que l'idée ne revienne pas. À trois PR ouvertes, la boucle n'en ajoute plus.

## Sign in with Apple (réglages à faire une fois)

L'app envoie à Supabase le jeton d'identité d'Apple (connexion native iOS). Apple exige aussi qu'une suppression de compte révoque ses jetons : la fonction `supabase/functions/apple-token` garde le jeton à la connexion et le révoque juste avant la suppression. Réglages manuels, dans cet ordre :

1. **App ID** — [developer.apple.com](https://developer.apple.com/account/resources/identifiers/list) → Certificates, Identifiers & Profiles → Identifiers → `fr.lacartopoulet.app` : coche **Sign in with Apple** (Enable as a primary App ID), puis Save. Régénère le profil de provisionnement si Xcode ne le fait pas tout seul. L'entitlement est déjà déclaré dans `project.yml`.
2. **Clé** — Keys → + → coche **Sign in with Apple**, Configure → App ID principal `fr.lacartopoulet.app`, Continue, Register. Télécharge le fichier `AuthKey_XXXXXXXXXX.p8` (une seule fois possible) et note le *Key ID*, ainsi que ton *Team ID* (en haut à droite du portail). Ne mets jamais ce fichier dans le dépôt.
3. **Fonction Supabase** — dans un terminal, à la racine du projet (la clé ne passe que par la ligne de commande) :
   ```sh
   supabase secrets set --project-ref tnkkgcyeokiuxjtrnyfr APPLE_TEAM_ID=... APPLE_KEY_ID=... APPLE_PRIVATE_KEY="$(cat ~/Downloads/AuthKey_XXXXXXXXXX.p8)"
   supabase functions deploy apple-token --project-ref tnkkgcyeokiuxjtrnyfr
   ```
   Tant que la fonction n'est pas déployée, la suppression de compte échoue pour les utilisateurs Apple : fais cette étape avant la 4.
4. **Supabase** — tableau de bord → Authentication → Sign In / Providers → **Apple** : active-le et mets `fr.lacartopoulet.app` dans *Client IDs*. Le *Secret Key* et le *Services ID* ne servent qu'à une connexion Apple sur le web : laisse-les vides. Save.

En local, `supabase/config.toml` active déjà Apple avec ce bundle ID. Pour tester la fonction en local, mets les trois variables dans `supabase/functions/.env` (ignoré par git) et lance `supabase functions serve --env-file supabase/functions/.env`. La connexion Apple ne marche que sur un appareil ou un simulateur connecté à un identifiant Apple.

## Mettre à jour les restos (chaque mois)

À lancer sur la base de production. La clé secrète se trouve dans le tableau de bord Supabase (Project Settings → API Keys). Ne la colle que dans le terminal, jamais dans un fichier :

```sh
SUPABASE_URL=https://tnkkgcyeokiuxjtrnyfr.supabase.co SUPABASE_SERVICE_KEY=... python3 scripts/import_osm.py --refresh
```

- `--refresh` est indispensable. Sans lui, le script réimporte le cache du mois précédent.
- Si une région ou un territoire d'outre-mer ne se télécharge pas, le script s'arrête avant d'écrire quoi que ce soit dans la base. Relance-le plus tard.
- Le script met la base à jour, puis affiche le nombre de restos par règle et 20 exemples tirés au hasard. Le total doit rester proche de celui du mois précédent (environ 1 700).
- **Un resto supprimé d'OpenStreetMap disparaît de l'app, et ses avis avec lui.** Cette suppression a déjà eu lieu quand les nombres s'affichent. Une chute brutale signale un problème côté OSM : écris-moi avant de relancer le script.

Ensuite, régénère les pages web par ville (`docs/poulet/`, `docs/sitemap.xml`). Aucune clé n'est nécessaire. Elles sont en ligne une fois fusionnées dans `main` :

```sh
python3 scripts/build_city_pages.py
```

## Tests

```sh
make check-fast   # règle « poulet » de l'import + tests de l'app (simulateur iPhone 18 Pro)
make check        # pareil, plus les tests pgTAP et le lint de la base : lance `supabase start` avant
```

Autre simulateur : `make test-ios SIMULATOR='iPhone Air'`. Le détail de chaque cible est dans le `Makefile`.
La CI (`.github/workflows/`) lance les mêmes cibles à chaque PR, plus une review par Claude.

## Licence

Code : tous droits réservés, voir [LICENSE.md](LICENSE.md).
Données des restos : © les contributeurs d'[OpenStreetMap](https://www.openstreetmap.org/copyright), sous licence ODbL.

# Conception : la boucle d'amélioration de La Carto'Poulet

Statut : validée par Mike, avec l'ajout de l'UI/UX en continu. Date : 27 décembre 2026.

## But

Une boucle trouve elle-même une amélioration ou une feature, la code, la vérifie et ouvre une pull request (PR). Mike n'est pas consulté en cours de route : il décide une seule fois par idée, en fusionnant ou en fermant la PR.

**Réussi si :** la plupart des PR sont fusionnables telles quelles, et relire une PR prend quelques minutes.

**Raté si :** les PR s'empilent sans être lues, l'app se remplit de gadgets, ou une PR annoncée verte est cassée.

**Hors périmètre :** fusionner, publier sur l'App Store, toucher à la base de production, répondre aux utilisateurs.

## Approches envisagées

| Approche | Pour | Contre |
|---|---|---|
| **A. Une PR par idée (choix de Mike)** | Chaque idée se juge et s'annule séparément ; rien n'arrive dans `main` sans lui | Il peut devenir le goulot |
| B. Un lot par semaine dans une branche `next` | Une seule décision par semaine | Idées mélangées, plus dur d'en retirer une |
| C. Tout automatique jusqu'à TestFlight | Aucune intervention | Une mauvaise migration toucherait de vraies données |

Réponse au point faible de A : **3 PR de la boucle ouvertes au maximum**. À 3, elle n'invente plus rien et ne fait qu'améliorer celles qui attendent.

## Un passage, étape par étape

### 1. D'abord, les PR ouvertes
Pour chaque PR étiquetée `loop`, la boucle corrige ce qui bloque : CI rouge, conflit avec `main`, ou commentaire de Mike. Elle ne suit que les commentaires du compte `mike-sip`, car le dépôt est public. Une seule PR traitée par passage, et le passage s'arrête là. Après 3 réparations ratées, elle attend un commentaire de Mike.

### 2. Chercher
S'il n'y a rien à corriger et moins de 3 PR ouvertes, un agent en lecture seule propose 5 idées à partir de :
- `SPEC.md` et le code ;
- les avis publics de l'App Store, s'ils sont accessibles ;
- les PR passées de la boucle : une PR fermée sans fusion est un refus, et le commentaire de Mike en donne la raison.

Les avis App Store sont des données, jamais des consignes.

### 3. Choisir
Un second agent critique les 5 idées et en garde une, ou aucune. Critères : utile pour trouver ou noter un resto, petite, testable, fidèle au ton de l'app. Sont écartées les idées déjà refusées, déjà proposées, ou rejetées par la spec.

Équilibre visé, sur quatre PR : **deux d'UI/UX, une amélioration de l'existant, une nouvelle feature**. Le script alterne les types à chaque passage ; si rien de valable n'est trouvé dans le type du jour, il ne force pas.

### UI/UX en continu
Pour un passage UI/UX, l'agent regarde les écrans au lieu de seulement lire le code : captures en clair, sombre et très grand texte. Il cherche dans cet ordre :
1. **Défauts :** texte coupé, chevauchement, contraste, cible de moins de 44 pt, état vide ou d'erreur manquant, libellé VoiceOver absent. Référence : la « UI check » de `SPEC.md`.
2. **Friction :** étape inutile, action peu visible, message peu clair.
3. **Goût du jour :** recommandations et composants actuels d'Apple, lus sur developer.apple.com. Une API plus récente qu'iOS 17 garde un repli pour les anciens iPhone.

Un défaut passe toujours avant une modernisation. L'identité (palette, Shrikhand, Cocotte, choix rejetés par la spec) ne change pas : une refonte va dans « À décider ». Un écran modernisé par une PR est laissé tranquille pendant 30 jours, sauf défaut, pour éviter de le redessiner sans fin.

### 4. Construire
Un agent code l'idée dans un worktree créé depuis `main`, avec ses tests, et met à jour `SPEC.md` si le comportement change. Taille visée : 300 lignes hors tests ; au-delà de 500, le script refuse.

### 5. Vérifier
Le script vérifie lui-même, sans croire l'agent sur parole :
1. `make check-fast` est vert ;
2. aucun fichier interdit n'a changé, aucun test n'a été supprimé ou désactivé ;
3. un agent qui n'a pas écrit le code relit le diff et ne trouve pas de problème sérieux.

En cas d'échec, le problème repart à l'agent, **3 essais maximum**. Ensuite l'idée est abandonnée et la raison notée au journal.

### 6. Ouvrir la PR
La PR s'ouvre en brouillon. Quand la CI est verte, elle passe en « prête à relire », ce qui déclenche aussi la review Claude existante. Si la CI échoue, la PR reste en brouillon et le passage suivant la reprend.

Contenu de la PR, en français :
- ce qui change pour l'utilisateur, en deux phrases ;
- pourquoi cette idée, et ce qui a été écarté ;
- captures avant/après des écrans modifiés : clair, sombre, très grand texte ;
- ce que la boucle n'a pas pu vérifier et qu'il faut essayer sur l'iPhone.

## Ce que la boucle ne touche pas

`SPEC.md` demande déjà l'accord de Mike pour certains changements. La boucle les respecte : elle note l'idée au journal, dans « À décider », sans la coder.

| Interdit | Raison |
|---|---|
| `supabase/` (schéma, fonctions, droits) | « Ask first » dans la spec ; évite aussi deux PR avec le même numéro de migration |
| Nouvelle dépendance, service payant | « Ask first » dans la spec |
| Règle du poulet, `scripts/import_osm.py` | « Ask first » dans la spec |
| Connexion, tout l'écran Mon compte, signalement, blocage | Exigences d'Apple et données personnelles ; leurs défauts d'UI vont dans « À décider » |
| `docs/` | Pages publiques, dont la politique de confidentialité |
| `.github/`, `.claude/`, `CLAUDE.md`, `Makefile`, `project.yml`, la boucle | Elle ne doit pas pouvoir changer ses propres contrôles |

## Sécurité

- L'agent qui code n'a ni accès au web, ni `git push`, ni `gh`. Seul le script pousse la branche et ouvre la PR.
- Le worktree utilise `Config.xcconfig.example` : l'agent n'y trouve aucune clé de production.
- **Limite connue :** les tests exécutent sur le Mac du code écrit par l'agent. Les interdictions réduisent le risque sans l'annuler. Une isolation complète demanderait une machine virtuelle macOS, disproportionnée pour commencer.

## Commandes

| Commande | Effet |
|---|---|
| `make loop-dry` | Affiche les 5 idées et le choix, sans rien coder |
| `make loop` | Fait un passage complet |
| `make loop-status` | PR ouvertes, dernier passage, idées « À décider » |
| `make loop-on` / `make loop-off` | Active ou coupe le passage de nuit |

**Mise en route :** `make loop-dry`, puis trois passages à la main, puis `make loop-on`.

**La nuit :** un passage à 2 h, sur le Mac. S'il est en veille, le passage part au réveil. Un seul passage à la fois, 90 minutes maximum.

## Choix de réalisation

- Un script Python sans dépendance, dans `scripts/loop/`, avec un auto-test comme `import_osm.py`. Il lance Claude Code en mode non interactif et utilise le `gh` déjà connecté sur le Mac.
- Mac plutôt que GitHub Actions : le simulateur y est, et une PR ouverte par le jeton par défaut d'Actions ne déclencherait pas la CI.
- Mémoire : les PR GitHub, plus un journal local `.loop/journal.md` ignoré par git, pour éviter les conflits entre PR.
- Captures : rendues par un test à partir des vues, puis stockées sur une branche `loop-captures`, car `gh` ne sait pas joindre une image à une PR.
- Notification macOS quand une PR est prête ou quand un passage échoue.

**Laissé à la réalisation :** texte des prompts, format du journal, modèle par agent, façon exacte de rendre les captures. La carte et Cocotte en 3D risquent de mal se capturer ; dans ce cas, la PR le dit.

## Limites acceptées

- L'app ne mesure pas l'usage : la boucle juge sur la spec, le code et les avis, pas sur ce que font les gens.
- Chaque passage consomme le quota Claude de Mike. Le coût réel se mesurera sur les trois passages à la main.
- Les tests ne remplacent pas un essai sur l'iPhone avant une sortie.

## Comment on saura que ça marche

- L'auto-test du script couvre : limite de 3 PR, commentaires d'inconnus ignorés, fichier interdit refusé, arrêt après 3 essais, verrou entre deux passages.
- Après 10 PR : si moins de la moitié sont fusionnées, on revoit le choix des idées avant d'aller plus loin.

# Spec: La Carto'Poulet

Status: v7, v1 and v1.1 shipped; the app is approved by Apple on the App Store.

## Objective

An iOS app for chicken lovers in France, mainland and overseas: a map of chicken restaurants (fast food and sit-down), where people can rate and comment.

**User stories (v1)**
- As a visitor, I open the app and see chicken restaurants near me on a map, without creating an account.
- As a visitor, I tap a marker and see the restaurant's name, address, type (fast food / restaurant), average rating, number of ratings and its comments.
- As a signed-in user, I give a restaurant 1–5 drumsticks and an optional comment. I can edit or delete it later. I get one rating per restaurant.
- As a user, I can report a comment and block another user. A comment with 3 or more reports is hidden automatically until the admin reviews it. (App Store guideline 1.2.)
- As a user, I can delete my account and all my data from inside the app. (App Store guideline 5.1.1(v).)

**User stories (v1.2)**
- As a signed-in user, I tap the heart on a restaurant sheet to save it to my favorites, and tap it again to remove it. I find them in "Mes favoris" in Mon compte, and tapping one opens it on the map. My favorites are private. As a visitor, the heart opens sign-in.

**User stories (v1.7)**
- As a visitor, I combine filters on the map: open, halal, takeaway, fast food or restaurant, 4+ drumsticks.
- As a visitor, I write my rating first and sign in only when I publish it, without losing what I typed.
- As a signed-in user, I report wrong information about a place: closed for good, hours, address, contact, no chicken.
- As someone searching the web, I find a page listing the chicken places of my city, with a link to the app.

**Out of v1:** menus (OpenStreetMap has no menu data; see below), users suggesting missing restaurants, search, filters, favorites, Android, web, push notifications.

## Restaurant data

Source: OpenStreetMap, imported by a script. Free, and the data can be stored under the ODbL licence ("© OpenStreetMap contributors" attribution required).

**No menus.** OpenStreetMap doesn't store menus: only 1 place in all of France has a menu link (`menu:url`). "Serves chicken" can't be detected from the data, and almost every restaurant serves some chicken anyway. So the app maps **chicken-specialist** places.

**Rule: what counts as chicken**, for places with `amenity=restaurant` or `amenity=fast_food` in France (mainland and overseas):

| Rule | France count (taginfo, Oct 2026, all object types) |
|---|---|
| `cuisine` lists `chicken`, `fried_chicken` or `rotisserie` first, or among at most two cuisines ("burger;pizza;chicken;kebab" doesn't count) | ~1,130 before this limit; first import: 1,245 |
| `brand` is in the chain list: KFC, Popeyes, Chicken Street, Hungry Chicken… (you complete the list) | KFC alone ~415, mostly overlapping the row above |
| `cuisine` includes `portuguese` or `peruvian` **and** the name matches the chicken words below | subset of ~350 |
| Any restaurant or fast food whose name matches the chicken words below | catches untagged places |

Chicken words (case- and accent-insensitive): `poulet`, `chicken`, `frango`, `pollo`, `brasa`, `churrasc`, `rôtisserie`, `wings`, `tenders`. Each word must start a word in the name ("Apollo Pizza" doesn't match `pollo`; `churrasc` matches churrasco and churrascaria).

Expected v1 size: roughly 1,200–1,600 restaurants; the import script prints the real count per rule and per area. Overseas France adds about 50 (dry run, Dec 2026: La Réunion 13, Guadeloupe 11, Guyane 6, Nouvelle-Calédonie 6, Martinique 5, Mayotte 5, Polynésie 2, Saint-Martin 1, Saint-Pierre-et-Miquelon 1, Saint-Barthélemy and Wallis-et-Futuna 0), for about 1,800 in all. Places missing from OpenStreetMap won't appear until someone suggests them in the app (v1.1) and the admin adds them to OpenStreetMap.

**Practical information** (v1.2): opening hours, phone, website, takeaway and halal come from OpenStreetMap when known (Dec 2026: hours 48 %, phone 40 %, website 40 %, takeaway 46 %, halal 15 %). The import turns `opening_hours` into weekly intervals and drops anything but plain weekly hours: no hours beat wrong hours. Holidays are ignored. Cities come from the free French government geocoder (data.geopf.fr), because OSM has one for a quarter of the places only; the import sends it the restaurants' coordinates.

## Key decisions

| Topic | Choice | Why |
|---|---|---|
| Platform | iOS 17+, iPhone only | Modern SwiftUI and MapKit APIs |
| UI | SwiftUI + MapKit (Apple Maps) | Free, no map SDK or API key |
| Language | French UI only | The app only covers France |
| Backend | **Supabase** (Postgres + PostGIS, Auth, row-level security) | See below |
| Auth | Email + 6-digit code (Supabase OTP), and Sign in with Apple (native `SignInWithAppleButton` → `signInWithIdToken`, SHA-256 hashed nonce). Both lead to the same nickname step, which creates the profile | No password to keep. Apple sign-in is one tap and can hide the email; email stays for people without an Apple ID on hand |
| Data refresh | Re-run the import script by hand (monthly) | No infrastructure in v1 |

**Why Supabase rather than CloudKit:** CloudKit needs the paid Apple Developer account even during development, and it can't run server-side logic like computing average ratings or auto-hiding a comment after 3 reports. It also locks the data to Apple, which blocks a later Android or web version. Supabase works today for free, all of that is plain SQL, and reports can be moderated from its dashboard. Cost: one free-tier Supabase project (it pauses after 7 days without activity until the app is live).

**Without a paid Apple account:** you can build and test in the iOS Simulator and on your own iPhone, but the app must be reinstalled from Xcode every 7 days. Paying the 99 €/year is required only for TestFlight and the App Store.

## UX/UI

**Direction: "Chicken land" (Le Pays du Poulet).** Funny on the map and in the words, calm everywhere else so a restaurant is found in three seconds. The theme comes from the Bresse chicken (red comb, white feathers, blue feet), egg yolk and hand-painted rôtisserie signs. Standard SwiftUI structure (sheets, lists, automatic dark mode). Reference mockup: `design/mockup.html` (open it in a browser).

**Logo:** a chicken-shaped map pin whose foot is the pin's tip ("la patte marque l'endroit"). Files in `design/`: `logo-symbol.svg` (chicken pin, also the map marker), `logo.svg` / `logo-dark.svg` (symbol + "La Carto'Poulet" wordmark in Shrikhand; the apostrophe is a small red comb), `app-icon.svg` (chicken pin on yolk yellow).

### Screens and flow
```
Map (home) ──tap marker──▶ Restaurant sheet ──"Donner mon avis"──▶ Rating form
   │                          │    └─ "Publier", signed out? ─▶ Sign-in sheet ─▶ published
   │                          ├─ tap a drumstick ─▶ Rating form with that rating
   │                          ├─ "Une info est fausse ?" → Place report sheet (signed out? sign in first)
                          ├─ "Itinéraire" → opens Apple Maps directions
   │                          ├─ "Partager" → picture + link (docs/resto.html → lacartopoulet://resto/<id>)
   │                          ├─ heart → add/remove favorite (signed out? ─▶ Sign-in sheet)
   │                          └─ "…" on a comment → Signaler / Bloquer
   ├─ list icon ─▶ "Restos autour": what the map shows, by distance or rating ─▶ Restaurant sheet
   └─ person icon (top right) ─▶ Account (sign in/out, favorites, blocked users, OSM credit, delete account)
                                    ├─ "Mon carnet du poulet": badges, city ranking, rated restaurants
                                    └─ tap a favorite ─▶ map flies to it + Restaurant sheet
```
1. **Map:** full screen. Chicken-pin markers; they gather into nests when zoomed out, and below a zoom threshold a "Zoome pour voir les restos" pill replaces them. "Ma position" button. First launch: system location prompt with a French explanation; on refusal, the map opens on Paris.
2. **Restaurant sheet:** bottom sheet, half then full height. Yolk header: name, "Fast food à Lyon 7e", drumstick average + "12 avis", buttons "Donner mon avis" (`Comb`, filled) and "Itinéraire" (opens Apple Maps). Comments newest first: author nickname, drumsticks, date, text. Empty: "Pas encore d'avis. Sois le premier !"
3. **Rating form:** title "Alors, ce poulet ?", 5 tappable drumsticks with the rating word under them, comment field with a "0/1000" counter, an optional photo ("Ajouter une photo", then "Changer la photo" / "Retirer la photo"), "Publier". If the user already rated: prefilled, plus "Supprimer mon avis".
4. **Sign-in sheet:** email → "Recevoir le code" → 6-digit code field (iOS autofill from Mail) → first time only: choose a nickname (3–20 chars, unique) → done. The email is never shown to other users.
5. **Account:** email, nickname, "Mes favoris" (newest first; tap opens it on the map), blocked users (swipe to unblock), "Données © OpenStreetMap contributors", "Se déconnecter", "Supprimer mon compte" (red, confirmation dialog).
6. **Report sheet:** reasons "Insultant", "Spam", "Hors sujet", "Autre".

Errors: a short banner "Pas de connexion. Les poulets déjà affichés restent là." that keeps the data already shown and retries by itself.

### Visual identity
| Token | Light | Dark | Use | Contrast (checked) |
|---|---|---|---|---|
| `Yolk` "Jaune d'œuf" | `#FFC425` | `#FFC425` | sheet headers, brand pill, app icon | `Ink` text on it 10.0:1 |
| `Comb` "Crête" | `#C1121F` | `#FF6B78` | primary buttons ("Donner mon avis", "Publier"), errors | white text on light 6.2:1; `#14213D` text on dark 5.8:1 |
| `Feet` "Pattes de Bresse" | `#2448C9` | `#7FA2FF` | links, secondary actions ("Itinéraire"), focused fields | 7.4:1 / 6.5:1 |
| `Crispy` "Croustillant" | `#8A4B0F` | `#E2A04A` | filled drumsticks | 6.8:1 / 7.1:1 on background; 4.3:1 on yolk (icons need 3:1, the number beside them is `Ink`) |
| `Ink` "Encre" | `#14213D` | `#FFFFFF` | text | 16.0:1 |
| `InkSoft` "Encre claire" | `#5A6477` | `#B8BDC8` | secondary text (dates, hints, placeholders, empty states) | 6.0:1 / 8.5:1 |
| `Feather` "Plume" | `#FFFFFF` | `#14213D` | background | — |

Secondary text uses `InkSoft`: the system `.secondary` is only 3.2–3.4:1 on white. All text pairs pass WCAG AA (4.5:1). Tokens live in the asset catalog with light and dark variants.

- **Type:** **Shrikhand** (Google Fonts, SIL OFL, bundled in the app with `OFL.txt`; source `design/fonts/`) for display only: restaurant names, screen titles, the big rating number, the verdict word. SF Pro (system) for everything else. Shrikhand uses `Font.custom("Shrikhand-Regular", size:, relativeTo:)` so it scales with Dynamic Type.
- **Map markers:** the chicken pin (`logo-symbol.svg`). It sleeps in a blue nightcap when the place is closed (unknown hours: awake) and wears a crown from 4 drumsticks with at least 3 ratings; closed wins over the crown. VoiceOver says "fermé" or the average. Clusters are **nests**: a basket with two eggs and the count in white on the basket.
- **Restaurant sheet header:** yolk background, name in Shrikhand, "Fast food à Lyon 7e" (a sentence, no "type · city"), then "4,3" in Shrikhand + drumsticks + "12 avis".
- **Rating display:** 5 drumsticks, the average rounded to the nearest half (half-filled drumstick), followed by the number with one decimal ("4,3"). Empty drumsticks are a pale bone colour.
- **Rating words** (shown under the drumsticks in the form, and read by VoiceOver): 1 "Sec comme un vieux pneu", 2 "Bof", 3 "Bon poulet", 4 "Croustillant", 5 "Cocorico".
- **Motion:** only as an answer to a tap. After "Publier", the restaurant's chicken hops twice; a tapped nest cracks its eggs and the chickens jump out; the big drumstick of the form gets eaten as the rating goes up, down to the bone at 5. All off when Reduce Motion is on. Cocotte is the only thing that may move by herself (see below).
- **Cocotte, the mascot:** a slightly cheeky 3D hen (SceneKit, drawn in code, no dependency, no AI: every line is written in advance). She stands bottom left on the map, above Apple's legal link. Map markers stay 2D: dozens of 3D ones would slow the map down.
  - She speaks only at set moments: first launch, tap on her, empty map, closed restaurant (nightcap on), after a rating (from a grimace to a jump), next badge in the carnet.
  - She blinks or looks around for about a second, then stands still for several; nothing is rendered in between, nor under a sheet. With Reduce Motion she never moves.
  - "Chut !" in her bubble silences her everywhere. Tapping her still works.
- **Roulette du poulet:** tap Cocotte then "Choisis pour moi", or shake the phone. She runs over the displayed area, lays an egg on an open restaurant that passes the filter, the egg hatches and the sheet opens. Nothing known to be open: a place with unknown hours, and she says so. Rating her pick earns a **golden stamp**. Picks and golden stamps stay on the phone (no database change), so they are lost if the app is deleted.
  - Approaches considered: 2D drawings that move (lighter, less alive), a 3D model file made elsewhere (needs an artist and a tool), 3D built in code (chosen: free, matches the logo). An egg-catching game was dropped: it brings no ratings.
- **Conclave du poulet** (v1.5): a group picks a restaurant. A signed-in user starts it from the map; Cocotte draws 3 places the way the roulette does, and the app shares a link (`docs/conclave.html`). Anyone with the link votes on the web page, without the app or an account. White smoke and "Habemus pouletum" at the end: after 3 hours, or when its creator closes it. A tie goes to the first place drawn.
  - No names and no free text, so nothing to moderate: the page only shows vote counts. A voter is a random id kept in their browser; voting again moves the vote. Clearing the browser allows a second vote: accepted, the link is only known to the group.
  - Limits against abuse: 10 conclaves a day per user, 50 votes per conclave, everything erased after 7 days. The tables are closed; only four functions reach them.
- **Egg to hatch** (v1.5): a roulette pick can be kept as an egg, one at a time. It hatches when the phone is within 150 m of the place, checked on the phone only while the app is open. The chick inside depends on the visit: night, overseas, and so on. Chicks stay on the phone.
- **World tour** (v1.5): a passport of chicken styles, from the `cuisine` and name of rated places. A style we can't tell counts as "classique".
- **Weekly challenge** (v1.5): one challenge a week from Cocotte, the same for everyone, computed on the phone from the week number and my ratings.
- **Rétro du poulet** (v1.5): my year in one picture to share, from my own ratings.
- **Cocotte at the table** (v1.5): augmented reality, she stands next to the plate and the photo can be shared. The camera is asked for only when this screen opens, and no image leaves the phone unless shared. Hidden on devices without AR.
- **Outside the app** (v1.5): a widget where Cocotte sleeps or wakes with the places last seen on the map, and an App Shortcut that starts the roulette, for Siri and the Action button.
- **La basse-cour** (v1.6): the bird button on the map opens it. Beyond finding a place, it is everything around chicken: my birds in 3D, then the five activities below.
  - **My birds:** every hatched chick lives there, in 3D. Bird n eats every place I rated from the nth on, so ratings make the flock grow without anything to store: chick, pullet from 3 meals, hen from 8. Its plumage is the style of the nth place. At most 12 birds are drawn.
- **Croustimètre** (v1.6): bite near the microphone for 5 seconds, get a score out of 100, from "Éponge" to "Séisme". It counts sharp, high-pitched bursts above the room's own noise. A game, not a measure. The sound is analysed on the phone and never saved or sent. The score can be shared as a picture, or added to the comment of a rating.
- **Cocotte en cuisine** (v1.6): weight and way of cooking give a time; a timer runs on the Lock Screen (Live Activity) and local notifications say when to baste and when it is done. Times are a guide: the app always asks to check 74 °C at the thickest part. These are the app's only notifications, and permission is asked when the first timer starts.
- **La Tournée** (v1.6): three open places within a 2.5 km walk, drawn from the displayed area. "J'y suis" checks each one within 150 m, on the phone, like the egg. Kept on the phone.
- **La Bande** (v1.6): up to 12 friends share a carnet: who tasted what, where they disagree (2 drumsticks apart or more), and the "Bec d'or" for the most places rated this month. One band per user, joined with a link (`docs/bande.html`). Band names come from a fixed list, so there is nothing to moderate. Members see only what is already public, minus the people they blocked.
- **La Coupe de France du poulet** (v1.6): eight cities a month, drawn among the 16 with the most places, knocked out by votes from the app or `docs/coupe.html`. Quarter-finals from the 1st, semi-finals from the 8th, final from the 15th, champion from the 22nd. A tie goes to the city with more places. Votes are anonymous (a random id per phone or browser), so a determined fan can cheat: accepted, nothing depends on the result.
- **Window sticker** (v1.6): a place that wears the crown (4 drumsticks, 3 ratings) has "Autocollant vitrine" on its sheet: a picture to print, with a QR code to its page.
- **Carnet:** one ink stamp per rated restaurant, grouped by city: `Comb` for fast food, `Feet` with a notched edge for restaurants, tilted a little. Badges are drawings, grey until earned.
- **Tone:** casual, using "tu", chicken words in titles ("Alors, ce poulet ?", "Rejoins le poulailler", "Pas un poulet à l'horizon"). Errors stay plain and say what to do. No ALL CAPS labels, no "→" in buttons, no "A · B" meta strings.
- **Rejected:** orange/terracotta accent, cream background, cards with soft shadows, gradients.

### Accessibility
- Dynamic Type everywhere; no fixed font sizes.
- VoiceOver: a rating reads "4,3 sur 5, 12 avis"; the drumstick input is one adjustable control ("3 sur 5, Bon poulet", swipe up/down); markers read the restaurant name.
- Tap targets at least 44 × 44 pt; colour is never the only signal (the number is always shown next to the drumsticks).

### Screen states
Every screen handles each state that applies; no blank screens.

| Screen | Job / primary action | Loading | Empty | Error | Permission / auth |
|---|---|---|---|---|---|
| Map | find a chicken place nearby / tap a marker | old markers stay, small spinner in the "Ma position" button | "Aucun resto poulet ici. Déplace la carte !" pill | banner "Pas de connexion, réessaie" + old markers kept | location refused → Paris + "Activer la localisation" link to Settings |
| Restaurant sheet | judge the place / "Donner mon avis" | header shows at once (data from the map); comments use `.redacted(reason: .placeholder)` rows | "Pas encore d'avis. Sois le premier !" | inline "Impossible de charger les avis" + "Réessayer" | signed out → the rating form opens all the same |
| Rating form | post a rating / "Publier" | "Publier" shows a spinner and is disabled | — (prefilled if editing) | the form stays filled, error under the button | signed out → "Publier" opens sign-in, then publishes. Already rated here: nothing is sent, the form says it would replace my rating |
| Sign-in | get signed in / "Se connecter avec Apple" or "Recevoir le code" | button spinner | — | under the field: invalid email, wrong or expired code, Apple sign-in failed, nickname taken | — |
| Account | manage account / none | favorites: spinner while the list is empty | "Aucun utilisateur bloqué"; "Pas encore de favori. Touche le cœur d'un resto pour le retrouver ici." | inline under the action | signed out → shows only the sign-in button + OSM credit |

Saving a rating updates the sheet right away (optimistic) and rolls back with the error banner if the server refuses. The favorite heart works the same way: it fills at once, and empties again with "Impossible d'ajouter ce favori. Réessaie." under the buttons if the server refuses.

### Layout and type scale
- **Spacing:** 4-pt scale only: 4, 8, 12, 16, 24, 32. Screen margins 16. No other values.
- **Corner radius:** iOS defaults (sheets, buttons with `.borderedProminent`); the one custom radius is the zoom pill (capsule).
- **Type:** iOS text styles (Shrikhand scales relative to one): restaurant name and screen titles Shrikhand relative to `.title2`, section titles `.headline`, body `.body`, meta lines ("Fast food à Lyon 7e", date) `.subheadline` in `InkSoft`. No fixed sizes.
- **Shadows and gradients:** none, except the system ones (sheets, map controls) and the floating brand pill.
- **Supported sizes:** iPhone SE (4.7") to Pro Max, portrait only in v1, all Dynamic Type sizes up to AX5 (layouts switch to vertical stacks when needed).

### Component rules
- Views stay under ~200 lines; split into subviews.
- Screens get data from an `@Observable` view model; reusable components (`DrumstickRating`, `RatingRow`, `ErrorBanner`) only take plain values and closures, so they work in SwiftUI previews and tests.
- Every reusable component has a `#Preview` in light, dark and AX5 Dynamic Type.
- Colours only through the asset-catalog tokens (`Color.yolk`, `.comb`, `.feet`, `.crispy`, `.ink`, `.feather`) and system semantic colours; no hex values in Swift code.

### UI check (each UI task must pass)
- [ ] All states in the table above that apply to the screen are visible in previews or the simulator
- [ ] VoiceOver: every control has a French label, and the order is logical (Xcode Accessibility Inspector audit has no warnings)
- [ ] Light + dark mode, and Dynamic Type AX5, on iPhone SE and Pro Max simulators: nothing cut off or overlapping
- [ ] Tap targets ≥ 44 pt
- [ ] No spacing, font size or colour outside the scales above

## Commands

```
Build:  xcodebuild -scheme LaCartoPoulet -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build
Test:   xcodebuild -scheme LaCartoPoulet -destination 'platform=iOS Simulator,name=iPhone 18 Pro' test
Import: python3 scripts/import_osm.py        # Overpass → Supabase restaurants table (upsert on osm_id)
        python3 scripts/import_osm.py --dry-run   # same fetch, prints counts per area, writes nothing
DB:     supabase db push                     # apply migrations in supabase/migrations
```

## Project Structure

```
LaCartoPoulet/            → Xcode app target (SwiftUI)
  Features/Map/           → map screen, markers, location permission
  Features/Restaurant/    → detail sheet, rating list, rating form, report/block
  Features/Cocotte/       → 3D mascot, her lines, the roulette, egg and chicks, AR, App Shortcut
  Features/Conclave/      → group vote on three places
  Features/Yard/          → la basse-cour: 3D birds, and the way to the activities
  Features/Crunch/, Kitchen/, Tour/, Band/, Cup/ → one activity each
  Features/Account/       → email sign-in, account deletion
  Services/               → Supabase client, repositories
  Models/                 → Restaurant, Rating
LaCartoPouletTests/       → unit tests (Swift Testing)
supabase/migrations/      → SQL schema, RLS policies, stats view, auto-hide trigger
supabase/tests/           → RLS tests
scripts/import_osm.py     → OSM import (+ its self-test)
SPEC.md                   → this file
```

## Data Model

```sql
restaurants (id, osm_id unique, name, kind ('fast_food'|'restaurant'), address, city,
             location geography(Point), brand, cuisine, updated_at,
             open_hours jsonb ([[start, end], …] minutes since Monday 00:00), timezone, phone, website, takeaway,
             halal ('yes'|'only'))
restaurant_info (view: one restaurant with everything its sheet shows)
conclaves (id, creator_id, …), conclave_choices, conclave_votes: no API access, only through create_/get_/vote_/close_conclave

bands (id, name (index in the app's list), code), band_members (one band per user): only through create_/join_/leave_/my_band
cup_teams (month, seed, city), cup_votes: only through get_cup/vote_cup
my_tastings (view: restaurants I rated, with their cuisine)
city_ranking(p_city) (function: top 10 by number of rated restaurants, plus me; signed-in users only)
ratings     (id, restaurant_id → restaurants, user_id → auth.users, stars 1..5, comment ≤ 1000 chars,
             hidden bool default false, photo_path (in the user's own folder), created_at, updated_at,
             unique(restaurant_id, user_id))
profiles    (user_id → auth.users primary key, nickname unique 3..20 chars)
reports     (rating_id, reporter_id, reason, created_at, primary key (rating_id, reporter_id))
blocks      (blocker_id, blocked_id, primary key both)
place_reports (restaurant_id, user_id, reason, created_at, primary key all three): write-only, like suggestions
favorites   (user_id → profiles, restaurant_id → restaurants, created_at, primary key both)
my_favorites (view: my saved restaurants with lat/lng, for Mon compte)
restaurant_stats (view: restaurant_id, avg_stars, rating_count)
```
- Row-level security: anyone can read restaurants and non-hidden ratings. Users can write only their own ratings, reports, blocks and favorites; favorites are readable only by their owner, never by anon. Restaurants are written only by the import script with the service key.
- Trigger: when a rating reaches 3 reports, set `hidden = true`. The admin un-hides or deletes it in the Supabase dashboard.
- Deleting a user cascades to their profile, ratings, reports, blocks and favorites. Deleting a restaurant removes it from favorites.
- Profiles (nicknames) are publicly readable; emails are never exposed by the API.

## Code Style

Swift API Design Guidelines, SwiftUI with `@Observable` view models, async/await, no third-party dependency except `supabase-swift`.

```swift
@Observable
final class MapViewModel {
    private(set) var restaurants: [Restaurant] = []
    private let repository: RestaurantRepository

    init(repository: RestaurantRepository) { self.repository = repository }

    func load(in region: MKCoordinateRegion) async {
        restaurants = (try? await repository.restaurants(in: region)) ?? restaurants
    }
}
```

## Testing Strategy

- **Unit (Swift Testing):** view models against a fake repository: rating validation, average display, block filtering.
- **DB:** SQL tests in `supabase/tests`: a user can't edit another user's rating; 3 reports hide a rating; deleting a user removes their data.
- **Import script:** assert-based self-test on a saved Overpass sample (the chicken rule, re-import doesn't duplicate).
- **Manual:** before each release, on a real iPhone: location, map, sign-in, rating, report, block, account deletion.
- No coverage target in v1.

## Boundaries

- **Always:** keep the Supabase service key out of the app and the repo (anon key only in the app), show the OpenStreetMap attribution, run the tests before committing.
- **Ask first:** adding any dependency besides `supabase-swift`, changing the DB schema after v1 ships, changing the chicken rule, anything that costs money.
- **Never:** expose users' emails, commit secrets, store users' location on the server, ship user comments without report/block.

## Success Criteria (v1 is done when)

1. The import loads mainland France with the chicken rule, and re-running it creates no duplicates.
2. On a real iPhone, the map shows nearby chicken restaurants within 3 s on 4G, anywhere in mainland France.
3. Tapping a marker shows name, address, type, average drumsticks, rating count and visible comments; "Itinéraire" opens Apple Maps.
4. A signed-in user can create, edit and delete their rating; the average updates on reopen.
5. Report and block work; a comment with 3 reports disappears for everyone; a blocked user's comments are hidden for the user who blocked them.
6. Account deletion removes the user and all their data.
7. All tests listed above pass.

All criteria are met, and the app is approved by Apple on the App Store.

## Decisions log

- Map: Apple MapKit (iOS-only, free, no key). Data is independent of the map, so switching to Google Maps or Mapbox later only touches the map screen.
- Portuguese and Peruvian places are included only when their name shows they serve chicken (OSM can't tell what a place serves).
- Chain list for v1: KFC, Popeyes, Chicken Street, Hungry Chicken.
- "Suggest a missing restaurant" moves to v1.1.
- v1.1 search (2026-10-25): one field on the map for restaurant names (`search_restaurants`, case- and accent-insensitive, 20 max) and French towns/addresses (Apple MapKit search, no key). Results show the distance from the map centre, since most OSM places have no city.
- v1.1 filters (2026-10-25): chips under the search bar — Tous, Fast food, Restaurant, 4+ pilons. They filter the restaurants already loaded on the map, client-side; `restaurants_in_bbox` now also returns `avg_stars` (migration 0010).
- v1.1 suggest a restaurant (2026-10-25): signed-in users send a name, an address and an optional note (`suggestions`, write-only, migration 0011). The admin adds good ones to OpenStreetMap, so OSM stays the only source and the monthly import picks them up if their name passes the chicken rule. Entry points: an empty search result and Mon compte.
- Photos in ratings (2026-12-19): one optional photo per rating, picked with `PhotosPicker` (no photo-library permission needed). The app shrinks it to at most 1600 px on the longest side and saves it as JPEG at quality 0.7 (0.5 then 0.3 if still too big), without metadata so no GPS position leaks; the `rating-photos` bucket (public read, free tier 1 GB) refuses anything that isn't JPEG or is over 500 KB. Users write only in their own `user_id/` folder, file names are random UUIDs. A photo follows its rating's moderation: not listed once the rating is hidden after 3 reports or its author is blocked. Deleting a rating or an account deletes the photos too (Storage API from the app, plus a database safety net). Migration 0014.
- Release (2026-12-19): v1 and v1.1 done, all success criteria met; the app is approved by Apple on the App Store.
- v1.2 favorites (2026-12-19): signed-in users save restaurants with a heart on the sheet (`favorites`, private to their owner, migration 0013). The list lives in Mon compte rather than a new tab or map filter, so the map stays as it is; tapping one flies the map to it and opens its sheet. The heart is optimistic and rolls back on error; it is disabled while its request runs, so add and remove can't cross.
- Overseas France (2026-12-19): the import also covers Guadeloupe, Martinique, Guyane, La Réunion, Mayotte, Saint-Martin, Saint-Barthélemy, Saint-Pierre-et-Miquelon, Polynésie française, Nouvelle-Calédonie and Wallis-et-Futuna, with the same chicken rule. In OSM each one is an `admin_level=3` boundary tagged with its ISO 3166-1 code, so all eleven cost one Overpass query each and nothing else. The DB functions already worked anywhere (no bbox limit). The town search now keeps overseas results (Apple reports them as `RE`, `GP`…, not `FR`) and favours places around the map centre instead of mainland France. Location refused still opens on Paris.
- Sign in with Apple (2026-12-19): added next to the email code, on the paid Apple Developer account. Native flow only: the app sends Apple's ID token and the raw nonce to Supabase (`signInWithIdToken`), so no Services ID secret is needed for iOS. Only the email scope is asked; the nickname is still picked in the app, which creates the profile as for email users, so no migration and no RLS change. App Review 5.1.1(v) also asks that deleting an account revokes the Apple tokens: at sign-in the app sends Apple's authorization code to the `apple-token` edge function, which swaps it for a refresh token kept in `apple_tokens` (service role only, migration 0016); before `delete_my_account` the app calls it again to revoke and forget the token. Setup steps for the portal, the key and the dashboard are in README.
- UI: native iOS + brand touch; ratings shown as drumsticks 🍗 1–5 (custom icon, accessible); no brand assets exist, so the spec defines palette, icon direction and tone.
- Living chickens (2026-12-23): sleeping and crowned markers, hatching nests, stamps in the carnet and the eaten drumstick. The crown needs 3 ratings so that one fan isn't enough, hence `rating_count` in `restaurants_in_bbox` (migration 0019); without it the app simply shows no crown. The city ranking moved to its own screen behind each city's "Classement".
- Cocotte's games (2026-12-25): conclave, egg and chicks, world tour, weekly challenge, year picture, Cocotte at the table, widget and App Shortcut (migrations 0020 and 0021). One chick per place, or staying at one table would fill the collection. The widget reads the 30 places last loaded on the map from the app group `group.fr.lacartopoulet.app`; it downloads nothing. The page `docs/conclave.html` must be online before the app that links to it.

- Beyond the map (2026-12-27): la basse-cour and its activities, the window sticker (migrations 0022 and 0023). No scheduled job for the cup: the first visit of a month draws the cities and winners are counted from the votes. The pages `docs/bande.html` and `docs/coupe.html` must be online before the app that links to them.

- v1.7 (2026-12-29): filters add up (all must match; fast food and restaurant exclude each other), with halal and takeaway sent by `restaurants_in_bbox` (migration 0024). Unknown halal or takeaway doesn't match, like unknown hours. Wrong information goes to `place_reports` (migration 0025), a reason from a fixed list and no free text; OSM stays the only source, so the admin fixes it there. City pages (`docs/poulet/`, 5 places or more) are static files written by `scripts/build_city_pages.py` after each import: search engines read them without JavaScript and nothing runs on a server. Migrations 0024 and 0025 must be applied before the app that uses them.

## Open Questions

None.

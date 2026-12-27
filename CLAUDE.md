# La Carto'Poulet

iOS app (SwiftUI + MapKit, iOS 17+) on Supabase. Product spec: `SPEC.md`. Setup: `README.md`.

## Layout
- `LaCartoPoulet/`: app sources. `LaCartoPouletTests/`: unit tests (fakes in `FakeAuthService`, `FakeRatingRepository`).
- `project.yml`: XcodeGen spec. The `.xcodeproj` is generated and git-ignored: never edit it.
- `supabase/migrations/`: schema, one file per change. `supabase/tests/`: pgTAP tests.
- `scripts/import_osm.py`: OpenStreetMap import, with a built-in `--self-test`.
- `scripts/loop/`: the improvement loop (`make loop`), design in `tasks/loop-design.md`. Its agents may only change the paths in `ALLOWED`.

## Verify before saying done
- `make check-fast`: import self-test + iOS unit tests. A Stop hook runs it when `.swift`, `.py`, `.sql` or `.yml` files changed; fix what it reports.
- `make check`: also `supabase test db` and `supabase db lint` on `public`. Run it after touching `supabase/`. It needs `supabase start` (Docker).
- Other simulator: `make test-ios SIMULATOR='iPhone Air'`.
- Before opening a PR, run `/code-review` on the diff and fix what it finds. CI then runs the tests and a Claude review (`.github/workflows/claude-review.yml`).
- Never call work finished while a check is red. Never skip or delete a test to make it pass.

## Rules
- New migration: add a pgTAP test in `supabase/tests/`, and check RLS (the anon key ships in the app).
- `Config.xcconfig` is git-ignored and holds keys: never commit it, never put the service_role key in it.
- UI text is French.

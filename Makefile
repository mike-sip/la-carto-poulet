# One entry point for humans, agents and CI. See CLAUDE.md.
SIMULATOR ?= iPhone 18 Pro

.PHONY: check check-fast generate test-ios test-py test-db lint-db

check: check-fast test-db lint-db   ## everything (DB targets need `supabase start`)

check-fast: test-py test-ios   ## what the agent's Stop hook runs

# Worktrees and fresh clones lack the git-ignored Config.xcconfig; the example is enough to build and test.
Config.xcconfig:
	cp Config.xcconfig.example $@

generate: Config.xcconfig
	xcodegen generate --quiet

test-ios: generate
	xcodebuild -quiet -scheme LaCartoPoulet -destination 'platform=iOS Simulator,name=$(SIMULATOR)' test

test-py:
	python3 scripts/import_osm.py --self-test

test-db:
	supabase test db

# plpgsql_check on our functions; `extensions` (PostGIS) is noisy and not ours.
lint-db:
	supabase db lint --schema public --level warning --fail-on warning

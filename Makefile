# One entry point for humans, agents and CI. See CLAUDE.md.
SIMULATOR ?= iPhone 18 Pro

.PHONY: check check-fast generate test-ios test-py test-db lint-db shots loop loop-dry loop-status loop-on loop-off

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
	python3 scripts/build_city_pages.py --self-test
	python3 scripts/loop/test_loop.py

test-db:
	supabase test db

# plpgsql_check on our functions; `extensions` (PostGIS) is noisy and not ours.
lint-db:
	supabase db lint --schema public --level warning --fail-on warning

# Pictures of the main screens in build/shots. xcodebuild hands TEST_RUNNER_* variables to the tests, without the prefix.
shots: generate
	mkdir -p build/shots
	TEST_RUNNER_SHOTS_DIR="$(CURDIR)/build/shots" xcodebuild -quiet -scheme LaCartoPoulet \
		-destination 'platform=iOS Simulator,name=$(SIMULATOR)' -only-testing:LaCartoPouletTests/ScreenshotTests test

# The improvement loop, see tasks/loop-design.md.
loop:          ## one pass: finds, builds and checks one idea, then opens a PR
	python3 scripts/loop/loop.py run
loop-dry:      ## shows the ideas, builds nothing
	python3 scripts/loop/loop.py dry
loop-status:
	python3 scripts/loop/loop.py status
loop-on:       ## one pass every night at 2 am
	python3 scripts/loop/loop.py on
loop-off:
	python3 scripts/loop/loop.py off

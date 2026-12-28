.PHONY: test test-only build app dmg install run clean db-up db-down db-psql db-test db-reset-test seed-demo demo

test: db-up
	swift test

test-only:
	swift test

build:
	swift build

db-up:
	bash scripts/db_up.sh

db-down:
	bash scripts/db_down.sh

db-psql:
	bash scripts/db_psql.sh

db-test:
	bash scripts/db_psql.sh shuzhi_test

db-reset-test:
	bash scripts/db_reset_test.sh

seed-demo:
	python3 scripts/make_demo.py

demo: app seed-demo
	open -n dist/树枝.app --args --db-name shuzhi_test

app:
	bash scripts/build_app.sh

dmg: app

install: app db-up
	bash scripts/install.sh

run: install

clean:
	swift package clean
	rm -rf dist

.DEFAULT_GOAL := help

FLUTTER ?= flutter
DART ?= dart
# Environment words are make goals, so resolve them before any recipe runs.
ENV_GOALS := $(filter dev prod,$(MAKECMDGOALS))
ifneq ($(strip $(ENV_GOALS)),)
ifneq ($(words $(ENV_GOALS)),1)
$(error Choose one environment: dev or prod)
endif
ifeq ($(filter run build-apk build-ios-simulator integration-test,$(MAKECMDGOALS)),)
$(error Use dev or prod with run, build-apk, build-ios-simulator or integration-test)
endif
SELECTED_ENV := $(if $(filter dev,$(ENV_GOALS)),development,production)
ifneq ($(origin APP_ENV),undefined)
ifneq ($(APP_ENV),$(SELECTED_ENV))
$(error APP_ENV conflicts with the selected environment $(ENV_GOALS))
endif
endif
override APP_ENV := $(SELECTED_ENV)
endif
APP_ENV ?= production
BLE_LICENSE ?= commercial
DEVICE ?=

export FLUTTER DART APP_ENV BLE_LICENSE DEVICE

.PHONY: help doctor devices deps run format format-check analyze test coverage \
	check ci integration-test build-apk build-ios-simulator brand-assets clean validate-config dev prod

help:
	@printf '%s\n' \
		'NodeLink development commands' \
		'' \
		'  make brand-assets         Regenerate logo and launcher icons (macOS Swift, Pillow)' \
		'  make deps                 Install dependencies' \
		'  make doctor               Inspect the Flutter toolchain' \
		'  make devices              List available devices' \
		'  make run [dev|prod]       Run the app; DEVICE is optional' \
		'  make format               Format Dart source' \
		'  make format-check         Check formatting without changing files' \
		'  make analyze              Run static analysis' \
		'  make test                 Run unit and widget tests' \
		'  make coverage             Run tests with coverage output' \
		'  make check                Check formatting, analyze, then test' \
		'  make ci                   Enforce the lockfile, then run check' \
		'  make integration-test [dev|prod]  Integration tests; DEVICE required' \
		'  make build-apk [dev|prod]  Build an Android debug APK' \
		'  make build-ios-simulator [dev|prod]  Build for the iOS simulator' \
		'  make clean                Remove Flutter build outputs' \
		'' \
		'Environment: dev=development, prod=production (default: prod)' \
		'Legacy option: APP_ENV=production|development is still supported' \
		'         BLE_LICENSE=commercial|nonprofit (default: commercial)' \
		'         DEVICE=<device-id>, FLUTTER=<executable>, DART=<executable>' \
		'' \
		'Example: make run dev DEVICE=<device-id>'

doctor:
	"$${FLUTTER}" doctor -v

devices:
	"$${FLUTTER}" devices

deps:
	"$${FLUTTER}" pub get

run: validate-config
	@set --; \
	if [ -n "$${DEVICE}" ]; then \
		set -- -d "$${DEVICE}"; \
	fi; \
	"$${FLUTTER}" run "$$@" \
		"--dart-define=ENV=$${APP_ENV}" \
		"--dart-define=BLE_LICENSE=$${BLE_LICENSE}"

format:
	"$${DART}" format .

format-check:
	"$${DART}" format --output=none --set-exit-if-changed .

analyze:
	"$${FLUTTER}" analyze

test:
	"$${FLUTTER}" test

coverage:
	"$${FLUTTER}" test --coverage

# Recursive recipes keep these steps ordered even when make is called with -j.
check:
	$(MAKE) format-check
	$(MAKE) analyze
	$(MAKE) test

ci:
	"$${FLUTTER}" pub get --enforce-lockfile
	$(MAKE) check

integration-test: validate-config
	@if [ -z "$${DEVICE}" ]; then \
		printf '%s\n' 'Set DEVICE=<device-id>; run make devices to list devices.' >&2; \
		exit 2; \
	fi
	"$${FLUTTER}" test integration_test -d "$${DEVICE}" \
		"--dart-define=ENV=$${APP_ENV}" \
		"--dart-define=BLE_LICENSE=$${BLE_LICENSE}"

build-apk: validate-config
	"$${FLUTTER}" build apk --debug \
		"--dart-define=ENV=$${APP_ENV}" \
		"--dart-define=BLE_LICENSE=$${BLE_LICENSE}"

build-ios-simulator: validate-config
	"$${FLUTTER}" build ios --simulator \
		"--dart-define=ENV=$${APP_ENV}" \
		"--dart-define=BLE_LICENSE=$${BLE_LICENSE}"

clean:
	"$${FLUTTER}" clean

validate-config:
	@case "$${APP_ENV}" in \
		production|development) ;; \
		*) printf '%s\n' 'APP_ENV must be production or development.' >&2; exit 2 ;; \
	esac
	@case "$${BLE_LICENSE}" in \
		commercial|nonprofit) ;; \
		*) printf '%s\n' 'BLE_LICENSE must be commercial or nonprofit.' >&2; exit 2 ;; \
	esac

brand-assets:
	python3 scripts/generate_brand_assets.py

# Environment selectors do not start a second Flutter process.
dev prod:
	@:

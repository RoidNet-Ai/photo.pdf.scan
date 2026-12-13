#!/usr/bin/env bash
# Run the on-device walk, and build it once more if the artifact mirror refuses
# the build.
#
# Gradle does not retry a 429 by itself. One refused POM disables the whole
# plugin repository and kills the build before the walk ever starts, which is
# what happened twice on 2026-12-13. That failure is worth a second attempt.
# A walk that ran and failed its own finders is not: retrying that would put a
# green retry over a real defect, so it fails on the first attempt and says so.
set -uo pipefail

attempts=2
backoff_seconds="${WALK_RETRY_BACKOFF:-60}"
log="${WALK_LOG:-/tmp/walk.log}"

throttled() {
  grep -qE "429|Too Many Requests|Could not resolve all artifacts|Could not resolve org\.|Could not GET 'https://repo\.maven\.apache\.org" "$log"
}

ran_at_all() {
  grep -qE "All tests passed|Some tests failed|[0-9]+ tests? passed|\+[0-9]+ ?-[0-9]+" "$log"
}

walk_failed_its_tests() {
  grep -qE "Some tests failed" "$log"
}

run_walk() {
  flutter drive \
    --driver=test_driver/integration_test.dart \
    --target=integration_test/screens_test.dart \
    -d emulator-5554 2>&1 | tee "$log"
}

attempt=1
while : ; do
  : > "$log"
  status=0
  run_walk || status=$?

  if [ "$status" -eq 0 ] && ran_at_all && ! walk_failed_its_tests; then
    echo "walk passed on attempt $attempt of $attempts"
    exit 0
  fi

  if [ "$status" -eq 0 ] && ! ran_at_all; then
    echo "::error::the walk produced no test result, so it cannot be read as having run"
    exit 1
  fi

  if walk_failed_its_tests; then
    echo "::error::the walk ran and failed its own tests on attempt $attempt of $attempts; not retrying, that is a real failure"
    exit 1
  fi

  if [ "$attempt" -ge "$attempts" ]; then
    echo "::error::the walk failed on attempt $attempt of $attempts; no attempts left"
    exit 1
  fi

  if ! throttled; then
    echo "::error::the walk failed for a reason other than artifact throttling; not retrying"
    exit 1
  fi

  attempt=$((attempt + 1))
  echo "attempt $attempt of $attempts: the artifact mirror refused the build; waiting ${backoff_seconds}s and building again"
  sleep "$backoff_seconds"
done

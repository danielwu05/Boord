#!/bin/sh
# Runs the date tests as if the computer were in several time zones.
#
# The tests use the local time zone, so one run only proves one place. Each
# zone here covers something the others do not:
#   America/Sao_Paulo    UTC-3; midnight was skipped or repeated until 2019
#   America/New_York     clock changes at 02:00
#   America/Havana       clock changes at midnight, still in use
#   Asia/Tokyo           UTC+9, no clock changes
#   Australia/Lord_Howe  clock changes of half an hour
#   Pacific/Kiritimati   UTC+14, the furthest ahead
#
# Usage, from any folder:
#   tool/test_time_zones.sh                       the date tests below
#   tool/test_time_zones.sh test/features/habits  other tests
#   ZONES="Asia/Tokyo Europe/Lisbon" tool/test_time_zones.sh
#
# Linux and macOS only: Windows ignores TZ. Exits with 1 if any zone fails.

cd "$(dirname "$0")/.." || exit 1

zones=${ZONES:-"America/Sao_Paulo America/New_York America/Havana Asia/Tokyo Australia/Lord_Howe Pacific/Kiritimati"}
[ $# -gt 0 ] || set -- test/core/day_test.dart test/data/models_test.dart test/review

failed=0
for zone in $zones; do
  echo "== $zone"
  TZ=$zone flutter test --concurrency=2 --reporter=failures-only "$@" || failed=1
done

[ $failed -eq 0 ] && echo "All zones passed." || echo "Some zones failed."
exit $failed

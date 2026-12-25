#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
bazel=${BAZEL:-../rattle/rattle/build/bazel}
test -f vendor/rattle-xml/xml/BUILD.bazel || { echo "Run git submodule update --init" >&2; exit 1; }
"$bazel" test //axis:axis_test //html:html_test //records:records_test //qualified:qualified_test @rattle_xml//xml:xml_test
for target in axis/axis html/html records/records qualified/qualified external/rattle_xml+/xml/xml; do
  base="bazel-bin/${target}_test_harness"
  test -s "$base.verdict"
  cmp "$base.verdict" "$base"
done
"$bazel" build //native:rnbridge //native:backend
test -s bazel-bin/native/rnbridge.theorem
export RATTLE_NOKOGIRI_LIBRARY="$PWD/bazel-bin/native/backend"
ruby tests/check.rb
python3 tests/proof_mutations.py
ruby bench/compare.rb --check
ruby tests/revisions.rb
ruby bench/workloads.rb
ruby bench/soak.rb
ruby bench/soak.rb large

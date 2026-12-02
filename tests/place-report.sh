#!/usr/bin/env bash
# Offline fixture and discrimination controls. No Muster installation required.
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
fixture=tests/fixtures/report
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
helper=scripts/place-report.sh
output=$work/output
summary=$work/summary
log=$work/log
fixed_warning='::warning::Unsupported or malformed Muster report. Using the native exit only.'
unset MUSTER_ENDPOINT MUSTER_BASE_URL MUSTER_A2A_ENDPOINT MUSTER_API_KEY MUSTER_A2A_TOKEN OPENAI_API_KEY MA_ANNOTATIONS

place() {
  : >"$output"
  printf 'summary prefix\n' >"$summary"
  GITHUB_OUTPUT=$output GITHUB_STEP_SUMMARY=$summary bash "$helper" "$@" >"$log" 2>&1
}
has() { grep -Fxq -- "$2" "$1"; }
missing() { ! grep -Fq -- "$2" "$1"; }
no_summary() { printf 'summary prefix\n' | cmp - "$summary"; }
fallback() {
  local status=$1 result=$2
  printf 'exit-code=%s\nresult=%s\n' "$status" "$result" | cmp - "$output"
  printf '%s\n' "$fixed_warning" | cmp - "$log"
  no_summary
}

hash_before=$(sha256sum "$fixture/check.json" "$fixture/check.md" "$fixture/merged/stack.json")
place "$fixture/check.json" 1 "$fixture/check.md"
{ printf 'summary prefix\n'; cat -- "$fixture/check.md"; } | cmp - "$summary"
has "$output" 'exit-code=1'
has "$output" 'result=failed'
has "$output" "report-json=$fixture/check.json"
for bucket in passed=0 failed=1 skipped=0 errored=0 total=1; do has "$output" "$bucket"; done
has "$log" "::error title=rfc1/Appendix E,file=cts/fixtures/minimal/missing_mandatory/Soul.md::must have required property 'voice'"
missing "$log" 'line='

# Accidentally selecting the input report as its own Markdown must not copy
# raw JSON to the step summary, even through a second local name.
cp -- "$fixture/check.json" "$work/same-report.json"
ln -- "$work/same-report.json" "$work/report-alias.md"
for markdown in "$work/same-report.json" "$work/report-alias.md"; do
  place "$work/same-report.json" 1 "$markdown"
  no_summary
  has "$log" '::warning::Muster Markdown summary is unavailable.'
  has "$output" failed=1
  has "$log" "::error title=rfc1/Appendix E,file=cts/fixtures/minimal/missing_mandatory/Soul.md::must have required property 'voice'"
  cmp "$fixture/check.json" "$work/same-report.json"
done

place "$fixture/merged/stack.json" 1
for bucket in passed=18 failed=7 skipped=2 errored=0 total=27; do has "$output" "$bucket"; done
no_summary

# Local, benign standalone and suite-level controls. A bad location degrades
# one annotation tier, while an active waiver keeps its finding out of output.
jq '
  .suites[0].findings = [
    {ruleId:"heartbeat/rate,marker:100%", level:"warning", message:"Observed 100%\r\nstatus", location:
      {uri:"examples/notes,one:two%.md", uriBaseId:"projectRoot", region:{startLine:7}}},
    {ruleId:"note/summary", level:"note", message:"No physical location", location:{logicalPath:"field.name"}},
    {ruleId:"path/relative", level:"warning", message:"No project provenance", location:{uri:"docs/sample.md", region:{startLine:8}}},
    {ruleId:"line/invalid", level:"warning", message:"File only", location:{uri:"docs/sample.md",uriBaseId:"projectRoot",region:{startLine:0}}},
    {ruleId:"uri/external", level:"warning", message:"Title only", location:{uri:"https://example.invalid/readme",uriBaseId:"projectRoot",region:{startLine:3}}},
    {ruleId:"rule/waived", level:"error", message:"Review exception", suppression:{owner:"team",reason:"approved",expires:"2099-12-31"}}
  ]' "$fixture/check.json" >"$work/tiers.json"
place "$work/tiers.json" 1
has "$log" '::warning title=heartbeat/rate%2Cmarker%3A100%25,file=examples/notes%2Cone%3Atwo%25.md,line=7::Observed 100%25  status'
has "$log" '::notice title=note/summary::No physical location'
has "$log" '::warning title=path/relative::No project provenance'
has "$log" '::warning title=line/invalid,file=docs/sample.md::File only'
has "$log" '::warning title=uri/external::Title only'
missing "$log" 'rule/waived'
missing "$log" 'field.name'
missing "$log" 'https://example.invalid'
[[ $(wc -l <"$log") -eq 6 ]]

jq '.suites[0].findings = [range(12) | {ruleId:("example/rule-"+tostring),level:"note",message:"Observed"}]' \
  "$fixture/check.json" >"$work/cap.json"
place "$work/cap.json" 1
[[ $(wc -l <"$log") -eq 9 ]]
has "$log" '::notice::+5 more, see the step summary'
has "$log" '::notice title=example/rule-7::Observed'
missing "$log" 'example/rule-8'

# Classification comes from supplied native status and actual v1 counts.
jq '.counts={total:1,passed:0,failed:0,skipped:0,errored:1}' "$fixture/check.json" >"$work/operational.json"
place "$work/operational.json" 2
for bucket in result=errored passed=0 failed=0 skipped=0 errored=1 total=1; do has "$output" "$bucket"; done
jq 'del(.suites[0].cases[0].evidence.findings) | .summary="Do not skip review" |
  .counts={total:1,passed:1,failed:0,skipped:0,errored:0}' "$fixture/check.json" >"$work/skip-word.json"
place "$work/skip-word.json" 0
has "$output" result=passed
jq '.counts={total:2,passed:1,failed:0,skipped:1,errored:0}' "$work/skip-word.json" >"$work/mixed.json"
place "$work/mixed.json" 0
has "$output" result=passed
jq '.counts={total:2,passed:0,failed:0,skipped:2,errored:0}' "$work/skip-word.json" >"$work/skipped.json"
place "$work/skipped.json" 0
has "$output" result=skipped
jq '.counts={total:0,passed:0,failed:0,skipped:0,errored:0} | .suites=[]' "$work/skip-word.json" >"$work/empty.json"
place "$work/empty.json" 0
has "$output" result=passed

# The exact v1 classifier disagrees with the verified passing counts above,
# using a harmless local npx stand-in instead of package or network access.
mkdir "$work/stubs"
cat >"$work/stubs/npx" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' 'Do not skip review'
STUB
chmod +x "$work/stubs/npx"
PATH=$work/stubs:$PATH TMPDIR=$work GITHUB_OUTPUT=$work/legacy-output \
  MA_VERSION=fixture MA_COMMAND=check MA_ARGS='' bash scripts/run.sh >"$work/legacy-log" 2>&1
has "$work/legacy-output" result=skipped
has "$output" result=passed

# Known sensitive strings may occur in ignored evidence or in selected
# fields. Only unaffected annotations and trusted output values are placed.
endpoint='https://endpoint-sentinel.invalid'
secret='test-key-sentinel'
jq --arg endpoint "$endpoint" --arg secret "$secret" '
  .suites[0].findings=[{ruleId:"example/example",level:"warning",message:($endpoint+" "+$secret)}]
  | .ignored={endpoint:$endpoint,secret:$secret}' "$fixture/check.json" >"$work/private.json"
printf '%s\n' "$endpoint $secret" >"$work/private.md"
MUSTER_ENDPOINT=$endpoint MUSTER_API_KEY=$secret place "$work/private.json" 1 "$work/private.md"
has "$log" '::warning::Muster summary withheld because it may contain sensitive data.'
has "$log" '::warning::Some Muster annotations were withheld because they may contain sensitive data.'
has "$output" failed=1
no_summary
for file in "$log" "$output" "$summary"; do
  missing "$file" "$endpoint"
  missing "$file" "$secret"
done
cp -- "$fixture/check.json" "$work/$secret.json"
MUSTER_API_KEY=$secret place "$work/$secret.json" 1 "$fixture/check.md"
fallback 1 failed
MA_ANNOTATIONS=false place "$fixture/check.json" 1
[[ ! -s $log ]]

for edit in '.schemaVersion="2"' '.schemaVersion=1' 'del(.schemaVersion)' \
  '.counts.failed=-1' '.counts.total=1.5' '.counts.total=2' '.suites[0].cases[0].evidence.findings="bad"'; do
  jq "$edit" "$fixture/check.json" >"$work/invalid.json"
  place "$work/invalid.json" 0 "$fixture/check.md"
  fallback 0 passed
done
printf '%s' '{not a report' >"$work/invalid.json"
place "$work/invalid.json" 1 "$fixture/check.md"
fallback 1 failed
cat -- "$fixture/check.json" "$fixture/check.json" >"$work/invalid.json"
place "$work/invalid.json" 2 "$fixture/check.md"
fallback 2 errored
cp -- "$fixture/check.json" "$work/"$'bad\nresult=passed.json'
place "$work/"$'bad\nresult=passed.json' 1 "$fixture/check.md"
fallback 1 failed
ln -s -- "$PWD/$fixture/check.json" "$work/link.json"
place "$work/link.json" 1 "$fixture/check.md"
fallback 1 failed

[[ "$hash_before" == "$(sha256sum "$fixture/check.json" "$fixture/check.md" "$fixture/merged/stack.json")" ]]
printf '%s\n' 'Offline report placement and legacy discrimination passed.'

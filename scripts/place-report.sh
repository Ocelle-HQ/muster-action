#!/usr/bin/env bash
# Place an explicit report and its optional, upstream privacy-projected Markdown.
# Usage: place-report.sh <report.json> <native-exit> [report.md]
set -euo pipefail

warn() { printf '::warning::%s\n' "$1"; }
if (( $# < 2 || $# > 3 )) || [[ ! $2 =~ ^(0|[1-9][0-9]{0,2})$ ]] || (( $2 > 255 )); then
  warn 'Expected a report path and a native exit from 0 to 255.'
  exit 2
fi
report=$1
native_exit=$2
markdown=${3:-}
if [[ -z ${GITHUB_OUTPUT:-} || $report -ef $GITHUB_OUTPUT || ( -n $markdown && $markdown -ef $GITHUB_OUTPUT ) ]]; then
  warn 'Action output destination is unavailable or aliases a report.'
  exit 2
fi

case $native_exit in
  0) result=passed ;;
  1) result=failed ;;
  *) result=errored ;;
esac

# Pass names only. jq obtains the values from its inherited environment.
sensitive_names=(MUSTER_ENDPOINT MUSTER_BASE_URL MUSTER_A2A_ENDPOINT MUSTER_API_KEY MUSTER_A2A_TOKEN OPENAI_API_KEY)
sensitive_jq='
  def secrets:
    env as $environment | $ARGS.positional | map($environment[.] | select(type == "string" and length > 0));
  def contains_secret($private): . as $text | any($private[]; . as $value | $text | contains($value));
'

regular_file() {
  local path=$1
  [[ -f $path && ! -L $path ]] || return 1
  while [[ $path == */* ]]; do
    path=${path%/*}
    [[ -z $path ]] && break
    [[ ! -L $path ]] || return 1
  done
}

safe_output_path() {
  local name value
  [[ -n $1 && $1 != *$'\r'* && $1 != *$'\n'* ]] || return 1
  for name in "${sensitive_names[@]}"; do
    value=${!name:-}
    if [[ -n $value && $1 == *"$value"* ]]; then return 1; fi
  done
}

write_outputs() {
  {
    printf 'exit-code=%s\nresult=%s\n' "$native_exit" "$result"
    if [[ -n ${placement:-} ]]; then
      printf 'report-json=%s\n' "$report"
      jq -r '.outputs[]' <<<"$placement"
    fi
  } 2>/dev/null >>"$GITHUB_OUTPUT"
}

placement=
# Read only the consumed v1 fields. Perform all structural checks before
# emitting supported surfaces, and never print jq input or parse diagnostics.
if regular_file "$report" && safe_output_path "$report" &&
  placement=$(jq -ces "$sensitive_jq"'
    def whole: type == "number" and . >= 0 and . <= 9007199254740991 and floor == .;
    def rows($name): if has($name) then .[$name] else [] end;
    def finding:
      type == "object" and (.ruleId | type == "string" and length > 0)
      and (.message | type == "string") and (.level == "error" or .level == "warning" or .level == "note")
      and (if has("suppression") then (.suppression | type == "object" and
        (.owner | type == "string" and length > 0) and (.reason | type == "string" and length > 0) and
        (.expires | type == "string" and length > 0)) else true end);
    def findings: rows("findings") | type == "array" and all(.[]; finding);
    def case_ok: type == "object" and (.evidence | type == "object" and findings);
    def suite: type == "object" and findings and (.cases | type == "array" and all(.[]; case_ok));
    def counts:
      type == "object" and ([.passed,.failed,.skipped,.errored,.total] | all(.[]; whole))
      and .total == (.passed + .failed + .skipped + .errored);
    def portable:
      type == "string" and length > 0 and length <= 900 and (test("^(?:/|[A-Za-z][A-Za-z0-9+.-]*:)|[\\\\[:cntrl:]]") | not)
      and (split("/") | all(.[]; . != "" and . != "." and . != ".."));
    def data: .[0:900] | gsub("%"; "%25") | gsub("[[:cntrl:]]"; " ");
    def property: data | gsub(","; "%2C") | gsub(":"; "%3A");
    def location:
      .location | if type == "object" and .uriBaseId == "projectRoot" and (.uri | portable) then
        {file:.uri, line:(.region | if type == "object" and (.startLine | whole and . > 0) then .startLine else null end)}
      else {file:null,line:null} end;
    def annotation:
      . as $finding | location as $location |
      {safe:[$finding.ruleId,$finding.message,($location.file // "")],
       text:("::" + (if .level == "note" then "notice" else .level end) + " title=" + (.ruleId|property)
         + (if $location.file then ",file=" + ($location.file|property)
            + (if $location.line then ",line=" + ($location.line|tostring) else "" end) else "" end)
         + "::" + (.message|data))};
    if length != 1 then empty else .[0] end
    | if type != "object" or .schemaVersion != "1" then empty else . end
    | select((.counts | counts) and (.suites | type == "array" and all(.[]; suite)))
    | secrets as $private
    | [.suites[] | (rows("findings")[], (.cases[].evidence | rows("findings")[])) | select(has("suppression") | not) | annotation] as $active
    | [$active[] | select(any(.safe[]; contains_secret($private)) | not) | .text] as $safe
    | .counts as $counts
    | {allSkipped:($counts.total > 0 and $counts.total == $counts.skipped),
       outputs: (["passed","failed","skipped","errored","total"] | map(. as $key | $key + "=" + ($counts[$key]|tostring))),
       annotations:$safe[0:8], omitted:([$safe|length - 8, 0]|max), withheld:($active|length > ($safe|length))}
  ' --args "${sensitive_names[@]}" 2>/dev/null <"$report"); then
  if [[ $native_exit == 0 ]] && jq -e '.allSkipped' <<<"$placement" >/dev/null; then result=skipped; fi
else
  placement=
  warn 'Unsupported or malformed Muster report. Using the native exit only.'
  write_outputs
  exit 0
fi

snapshot=
trap 'if [[ -n $snapshot ]]; then rm -f -- "$snapshot"; fi' EXIT
if [[ -n $markdown ]]; then
  # Inspect and then place the same local bytes; never reread the source.
  if [[ $markdown -ef $report || -z ${GITHUB_STEP_SUMMARY:-} || $GITHUB_STEP_SUMMARY -ef $report ||
        $GITHUB_STEP_SUMMARY -ef $markdown || $GITHUB_STEP_SUMMARY -ef $GITHUB_OUTPUT ]] ||
     ! regular_file "$markdown" || ! snapshot=$(mktemp 2>/dev/null) ||
     ! cat -- "$markdown" 2>/dev/null >"$snapshot"; then
    warn 'Muster Markdown summary is unavailable.'
  elif ! jq -eRs "$sensitive_jq"'secrets as $private | contains_secret($private) | not' \
        --args "${sensitive_names[@]}" >/dev/null 2>&1 <"$snapshot"; then
    warn 'Muster summary withheld because it may contain sensitive data.'
  elif ! cat -- "$snapshot" 2>/dev/null >>"$GITHUB_STEP_SUMMARY"; then
    warn 'Muster Markdown summary is unavailable.'
  fi
fi
write_outputs

if [[ ${MA_ANNOTATIONS:-true} == true ]]; then
  if jq -e '.withheld' <<<"$placement" >/dev/null; then
    warn 'Some Muster annotations were withheld because they may contain sensitive data.'
  fi
  # GitHub limits workflow annotations. Place at most eight plus one tail.
  jq -r '.annotations[], (select(.omitted > 0) | "::notice::+" + (.omitted|tostring) + " more, see the step summary")' <<<"$placement"
fi

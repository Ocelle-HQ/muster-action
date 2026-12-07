# Report placement development

This authoring slice tests local placement of a Muster JSON report in the
action repository. Use a report that Muster has already projected for
disclosure. The helper records the JSON path, result and counts as step
outputs. It can append projected Markdown to a step summary and emit a
bounded set of annotations. The report producer is responsible for removing
private data before placement.

## Exercise the helper locally

Use Bash and jq. Provide an output file and the CLI's actual exit status. To
include a step summary, provide the summary destination and the corresponding
privacy-projected Markdown report. Set `MA_ANNOTATIONS=false` to suppress
annotations.

```bash
(
  set -eu
  scratch=$(mktemp -d)
  trap 'rm -rf -- "$scratch"' EXIT
  export GITHUB_OUTPUT="$scratch/output"
  export GITHUB_STEP_SUMMARY="$scratch/summary"
  touch "$GITHUB_OUTPUT" "$GITHUB_STEP_SUMMARY"
  bash scripts/place-report.sh tests/fixtures/report/check.json 1 tests/fixtures/report/check.md
  cat "$GITHUB_OUTPUT" "$GITHUB_STEP_SUMMARY"
)
```

## Run the offline tests

From the repository root, run:

```bash
bash tests/place-report.sh
```

The same command runs in the isolated report-placement CI job. The tests use
checked-in report fixtures from Muster. For fixture updates, follow the
recorded provenance and keep the original projected bytes. Use synthetic
inputs for disclosure tests. [Fixture provenance](../tests/fixtures/report/README.md)

This slice is for contributors. Action v2 command wiring, version selection,
artifact upload and registry integration are deferred.

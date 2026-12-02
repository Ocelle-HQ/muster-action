# Muster report fixtures

These files preserve the exact bytes shipped in [Ocelle-HQ/muster at 8ba4e57e](https://github.com/Ocelle-HQ/muster/tree/8ba4e57e0721b5a78d109874500ba8cc8615db48/fixtures/report).

| Local file | Source path | SHA-256 |
| --- | --- | --- |
| `check.json` | `fixtures/report/check.json` | `b54a9b6dff10309d55a5b274c041d79bc5aca3b4786318b89695a2deb21a1c6f` |
| `check.md` | `fixtures/report/check.md` | `57cf11d07566f1e3236e66c7d4f66b99ad6f50f952c7861b69a7c486736a5592` |
| `merged/stack.json` | `fixtures/report/merged/stack.json` | `e083bfc8b13eca66448434e394953874e57c496fc131b6dacd74531a9a847cc7` |

The check pair records one failed RFC-1 case. Its finding names a repository-relative file and the logical field `voice` without a line number. The merged JSON records 27 cases across 14 suites: 18 passed, 7 failed, 2 skipped, and 0 errored. Both reports record exit 1. The upstream merged fixture directory includes JSON, JUnit and SARIF. Its Markdown counterpart is absent at this revision.

# Contributing to Logit for LubeLogger

Thanks for wanting to help. This is a small project run by one maintainer, so a
little process up front saves everyone a wasted pull request.

## Start with an issue

1. **Open an issue, or comment on an existing one**, describing what you want to
   change and why.
2. **Wait for a maintainer to agree** on the approach before you write code.
3. Then open the pull request and link the issue.

A pull request without an agreed issue may be closed, even if the code is good:
the same problem may already be solved on an unreleased branch, or the app may
have made a deliberate choice you could not see from outside.

Changes to **security or compatibility** need an explicit yes in the issue first:
TLS and certificate trust, permissions, where the API key is stored, launcher
shortcuts, `applicationId`, anything that could break an existing install or a
supported server version.

## Setup

```sh
git clone https://github.com/YOUR_USERNAME/logit-for-lubelogger.git
cd logit-for-lubelogger
just hooks          # once per clone: refuses a commit message in the wrong format
flutter pub get
```

Use the Flutter version pinned in
[.github/workflows/ci.yml](.github/workflows/ci.yml).

The layout and the reasoning behind it are in [AGENTS.md](AGENTS.md) and
[docs/](docs/); read the doc for the area you touch before you change it.

## Making changes

- **Branch from `dev` and open the pull request into `dev`**, never `master`.
  `master` receives release pull requests
  ([docs/branching.md](docs/branching.md)).
- Keep a pull request to one fix or feature.
- Code comments, documentation and commit messages are **English**.
- **Commit messages** are one line, [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/):
  `fix(auth): stop logging out on 403`. No body, no trailers. The hook from
  `just hooks` enforces it.
- **User-visible text** goes through `AppLocalizations`, never a hardcoded string.
  Add new keys to every `.arb` in `lib/l10n/`, then run `just l10n-check` and
  `just l10n-glue`. Translations you cannot write are fine to leave to the
  maintainer: say so in the pull request.
- **Every new control** (button, field, list tile, sheet) gets a diagnostic id
  (`.tagged('area.thing')`), see [docs/diagnostics.md](docs/diagnostics.md).
- **Server fields and routes** are copied from the
  [LubeLogger server source](https://github.com/hargata/lubelog), not guessed.
  See [docs/api-server.md](docs/api-server.md) and
  [docs/api-records.md](docs/api-records.md). A change that reads or writes a new
  server field also gets a test in `test/contract/`, run against real servers with
  `just test-contract` (needs Docker).

## Checks

Every pull request into `dev` runs CI (format, analyze, the test suite, the
contract tests and a debug APK build), and it has to be green before it is merged.
To find problems sooner, run the same checks locally:

```sh
dart format lib test tool
flutter analyze
flutter test
flutter build apk --debug
```

A new feature or bug fix comes with a test, and a test for a fix should fail when
the fix is reverted. A layout change is tested at text scale 1.0, 1.5 and 2.0.

## Reporting bugs and requesting features

- **Bugs:** use *Settings → Report a bug or an idea* in the app. It can attach a
  redacted log that you review before it is sent.
- **Features and changes:** use the issue templates.
- Problems with the LubeLogger server itself belong in
  [its own tracker](https://github.com/hargata/lubelog/issues).

## License

By contributing you agree that your work is licensed under
[AGPL-3.0](LICENSE), like the rest of the project.

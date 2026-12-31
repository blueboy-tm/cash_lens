# Contributing to Cash Lens

Cash Lens is a general-purpose, offline-first financial application. Contributions should preserve the simple single-currency experience while allowing users to compose more advanced workflows using the same general financial primitives.

## 1. Plan and agree on scope

- Define the problem, expected behaviour, non-goals, and acceptance criteria before implementation.
- Discuss architectural, schema, migration, dependency, and user-visible changes with the maintainers before making them. Record decisions and unresolved questions in the relevant issue or design document.
- Keep changes focused. Avoid unrelated refactoring, formatting, dependency upgrades, or feature additions in a bug-fix branch.
- Do not hardcode individual people, businesses, account names, or a particular user's workflow. Use general accounts, transactions, counterparties, and configurable behaviour.

## 2. Branch workflow

`master` is the integration branch. Do not commit, push, or force-push directly to it for routine development.

Start from a clean and up-to-date `master`:

```sh
git switch master
git fetch origin
git pull --ff-only origin master
git switch -c fix/goal-01-atomic-transfer
```

Use lowercase, hyphen-separated branch names:

- `feat/<short-purpose>` for a feature.
- `fix/<short-purpose>` for a defect.
- `refactor/<short-purpose>` for internal restructuring without behaviour changes.
- `test/<short-purpose>` for test infrastructure or coverage.
- `docs/<short-purpose>` for documentation.
- `chore/<short-purpose>` for maintenance, tooling, or dependencies.

Include a goal or issue identifier when useful (for example, `fix/goal-01-atomic-transfer`, `chore/goal-01-dependencies`, or `refactor/transaction-pagination`). Keep branches short-lived and focused on one agreed change or related set of changes. Do not overwrite another contributor's local work or rewrite public history without explicit coordination.

## 3. Commits

Use Conventional Commits: `<type>(<scope>): <imperative summary>`. Scope is optional when the change clearly spans the project. Write concise English summaries, preferably no longer than 72 characters.

Examples:

- `docs(contributing): define development workflow`
- `test(database): cover failed transfers and year boundaries`
- `fix(database): make account transfers atomic`
- `fix(backup): validate backups before restoring`
- `refactor(transactions): replace pagination dependency`
- `chore(deps): update compatible Flutter dependencies`

Use `feat`, `fix`, `refactor`, `test`, `docs`, `chore`, `build`, `ci`, or `perf` as appropriate. Describe the reason and any migration or compatibility implications in the commit body when needed. Mark breaking changes with `!` and a `BREAKING CHANGE:` footer explaining the impact and upgrade path.

Each commit should represent one coherent, independently understandable change. Review `git status`, `git diff` and the staged diff before committing. Stage only the intended files. Never include passwords, tokens, signing keys, personal financial records, actual customer databases, local configuration, cache directories, or generated build outputs.

## 4. Development and verification

Use a supported Flutter/Dart toolchain. Record the exact SDK and target platform in verification results. Install dependencies with `flutter pub get`, preserving the committed `pubspec.lock` except for deliberate, reviewed changes. Run `flutter pub outdated` to assess versions; do not indiscriminately upgrade every package. Review major-version migrations separately, update generated Drift code consistently when its schema or generator changes, and test the resulting application.

For implementation changes, run the applicable checks before committing:

```sh
flutter pub get
flutter analyze
flutter test
```

Run `dart format` on changed Dart files and check `git diff --check`. Build and smoke-test the affected platform where possible, for example `flutter build linux --debug`. Do not claim a platform or an empty test suite passed functional tests. Report any skipped check and why it could not run.

For a bug fix, reproduce the problem with a regression test before changing the implementation. A deliberately failing reproduction is useful locally, but do not merge known failing regression tests. The fix and its regression coverage must pass before a pull request is ready. Use isolated synthetic SQLite fixtures and never test destructive operations against a real user's database.

Financial changes need explicit coverage for atomic operations, amounts and currencies, rounding, balances, boundaries, errors, and linked edits/deletions where relevant. Backup or migration changes must preserve the original database on failure and verify recovery and compatibility with relevant old formats. Single-currency flows must remain usable without exchange-rate inputs. Tests must not depend on a particular customer, merchant, exchange provider, or live exchange rate.

## 5. Review, pull requests, and merge

- Before committing, review the scoped diff and verification results. The maintainer reviews the change and any unresolved design questions.
- Push only the intended feature/fix branch after approval. Do not push secrets, real backups, or unreviewed unrelated changes.
- Open a pull request targeting `master`. Describe the purpose, changes, test results, any migration impact, remaining risks, and screenshots for UI changes where useful.
- A pull request must pass the agreed tests, analysis, and review before merging. Resolve conflicts on the work branch and re-run the relevant verification. Preserve meaningful commits or squash only when the maintainer explicitly agrees.
- Merge and release only with maintainer approval. After verifying the merge on `master`, clean up the merged local and remote branch as agreed; do not delete unmerged branches or work in progress.

## 6. Documentation and integrity

Keep the relevant design decisions, user-visible behaviour, compatibility notes, and test instructions current with the code. Use generic, fabricated examples in all repository material. The contribution workflow applies to humans and automated contributors alike.

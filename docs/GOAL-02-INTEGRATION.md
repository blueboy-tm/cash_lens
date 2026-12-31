# Goal 02 — Integrated, opt-in financial workspace

> Historical development checkpoint. Version 2 now opens by default following
> maintainer approval; see [the current milestone](GOAL-02-OPERATIONS-REPORTS.md)
> and [README](../README.md). Actual legacy migration is still user-reviewed.

The existing v1 application and database remain the default. The new workspace
is available through the **same application entry point**, explicitly enabled:

```sh
flutter run -d linux --dart-define=CASH_LENS_V2=true
flutter build linux --debug --dart-define=CASH_LENS_V2=true
```

A desktop launch may also pass `--ledger-v2`. The new workspace uses its own
`cash-lens-v2/ledger.sqlite` under application documents, never the existing
`cash_lens.sqlite`. No automatic migration or real-user data changes.

## Integrated

- Worker-isolate SQLite repository with serialized calls, file persistence,
  read projections, real account statements, search and 50-row pages.
- Shared modern Persian theme; dashboard shows current positions and
  period-filtered income, spend, realized/expected trade margin and realized FX
  independently per currency; default currency first; no unpriced mixed total.
- User-created currencies and categories, accounts and counterparties. General
  opening, income, expense, transfers, split destinations, cross-currency
  conversions, cost/charge split purchases with optional exact percentage
  calculation, automatic oldest-first payment or explicit allocation.
- Details, full charge cancellation, actual merchant refund, unused credit
  return and dependency-checked record correction. Failed transaction form
  submission keeps its input. Desktop refresh remains desktop-only.
- On initial setup choose fresh ledger, v1 transition, or verified v2 restore.
  A v1 transition reads a selected backup and creates a validated read-only
  standalone historical archive and new ledger in a staged directory. The user
  must choose each included account's name, type, currency and exact signed
  opening; excluded accounts remain in history. No old float amount, personal
  flag or transaction pairing is inferred as financial truth. The source
  cannot be replaced by migration. No migration writes into an existing
  workspace. Archive browsing is read-only.
- Separate consistent v2 ledger and optional legacy archive backup snapshots.
  Desktop picker saves a new file, mobile share uses a staged snapshot.
  Restore is intentionally limited to a fresh workspace, refusing replacement
  of an existing ledger. The legacy archive can accompany a fresh v2 restore.

## Verification

111 automated tests passed (including previous 102 tests and nine new tests
for migration, worker persistence, input, backup and actual widgets).
Analyzer clean. Linux debug build of the main entry point with v2 enabled
and a native isolated smoke launch passed. File integrity verified; synthetic
3 accounts / 4 operations end in 10,070 TRY cash, both counterparties zero,
50 TRY realized trade margin and 20 TRY realized FX profit.

Seven Flutter widget captures were rendered at phone-like dimensions from
actual persisted synthetic records, not mockups or a mobile platform build.
The separately runnable `tool/workspace_screenshots_test.dart` records
this render flow, using explicit disposable workspace and output directories.

## Remains before replacing the current app

- Maintainer review of the opt-in UI, native file-picker/share behaviour on
  Windows/macOS/Android/iOS, and platform builds. The new UI has not been
  tested natively on those platforms; v1 remains the default.
- Final rollout decision, verified actual opening amounts and cutover date,
  backup/rollback strategy and user approval. Real migration is intentionally
  not executed by this checkpoint.
- Core supports additional operations not all surfaced in this first UI:
  partial cancellations, explicit application of retained credit, exchange
  fees, category filtering, account/category archival and richer editing
  workflows. Existing v1 privacy toggle and direct page jump need parity.
- Statements are bounded on the UI but computed by the worker from a full
  account history; optimize database-side pagination for very large ledgers.
- Current-value cross-currency valuation and historical replay policy remain
  separate decisions. Restore into an existing v2 workspace needs its own
  reviewed rollback workflow and is not enabled.

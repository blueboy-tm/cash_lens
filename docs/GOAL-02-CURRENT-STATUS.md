# Goal 02 — reviewed development checkpoint

> Historical development checkpoint. Version 2 now opens by default following
> maintainer approval; see [the current milestone](GOAL-02-OPERATIONS-REPORTS.md)
> and [README](../README.md). Actual legacy migration is still user-reviewed.

This supersedes the earlier isolated/integration checkpoint documents as the
current status of the opt-in v2 workspace. The existing v1 app remains the
default entry point. No production ledger has been migrated or changed.

## Verified features

- Exact integer minor-unit arithmetic, linked multi-currency postings,
  receivables/payables, purchase splits, credits, FIFO/manual payment
  allocation, historical FX basis, actual refunds, and dependency-safe
  corrections. Direct income, realized trade and FX result are reported
  separately; expected trade margin is not included in realized earnings.
- Independent books, a catalog with additive v1/v2-to-v3 metadata migration,
  rename, switching, backup import into a new book, reversible trash, and
  typed-confirmation permanent deletion only from trash. Purge uses a scoped
  quarantine and durable recovery state; external backups and other books are
  not part of the deletion.
- Account edit/archive/restore, unused-account deletion, and manual per-book
  account ordering. Ordering is a local display preference stored separately
  from monetary data; a standalone ledger backup does not include it.
- Precise currency-aware grouped amount input and decimal validation; rate
  entry in either direction, verification preview, and separate locking of
  a counterparty's ordinary currency position before later payment.
- Independent date display settings, full transaction timestamps,
  Persian/English/Turkish/Kurmanji UI labels, light/graphite-dark/system theme,
  responsive cards and forms, semantic balance colors, and rounded ink
  clipping. Native GTK titlebar appearance is connected; Windows DWM support
  is implemented but not built or run on Windows. Kurmanji uses English
  native Material date/time controls where Flutter lacks a locale.
- Read-only v1 archive and explicit reviewed opening balances with validated
  backup/restore, rather than guessing historical currencies or debts.
- Independent Codex static code review, follow-up regressions and documented
  limitations in [CODEX-REVIEW-FOLLOWUP.md](CODEX-REVIEW-FOLLOWUP.md).

## Verification

Flutter 3.47.7 stable / Dart 3.13.5, Linux x64:

- Independent legacy safety branch: 57 tests passed; analyzer clean.
- Integrated branch: 150 automated tests passed, one optional external
  synthetic-fixture audit skipped in the default suite (separately verified).
- Analyzer clean, Linux debug build with `CASH_LENS_V2=true` passed and was
  launched in an isolated synthetic workspace. Existing test books were
  preserved through catalog upgrades.
- Responsive RTL/LTR tests, enlarged text, actual clock picker, backup
  import, trash/restore/purge, mouse/touch ordering, theme sync, and
  card-clipping tests passed.
- No native Windows, macOS, Android or iOS builds are claimed by this checkpoint.

## Next milestone

Expose the existing core's partial purchase cancellation, retained-credit
allocation and optional exchange fees; add per-currency reports and charts
with explicit period/category filters. Do not invent conversion rates or
combine unpriced currencies. Original entered quote preservation and
purchase-linked rate locking require a separately reviewed design; retain
the current safety guards. Database-side pagination, richer historical
editing/replay, v1 parity details, and validated cross-platform testing
remain before rollout. Actual old-ledger transition and default entry-point
switch require maintainer review and approval.

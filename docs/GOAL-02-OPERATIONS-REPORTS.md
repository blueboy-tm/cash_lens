# Goal 02 — advanced operations and reports

This milestone continues from the reviewed opt-in v2 checkpoint and adds no
financial database schema changes.

## Advanced financial operations

- Partial cancellation identifies the original purchase share, explicit cost
  and charge portions, and validates both against their remaining amounts.
  Cancellation does not fabricate a merchant refund; actual returned money
  is recorded independently, limited to the remaining refundable cost.
- Retained credit may be allocated to a chosen outstanding obligation without
  creating a cash or bank movement. Linked allocation/cancellation/correction
  operations without postings appear as zero-delta statement audit rows.
  The details expose the beneficiary, currency, applied amount and margin;
  corrections still follow existing dependency guards.
- An exchange may include a separately paid fee from an explicitly chosen
  owned account in its actual fee currency. The optional fee is disclosed in
  the confirmation and transaction details. Net FX includes that fee once;
  reporting it separately is informational, not another deduction.

## Reporting

- Select a single currency, all or a selected category, last seven days,
  calendar month/year, or custom inclusive calendar dates.
- Totals and chart flows are exact integer minor units, reconciled against
  the ledger report. Historical corrections can produce signed values;
  opening principal and internal transfers are never treated as income.
- Chart buckets are local calendar days, months or years depending on range,
  with an interactive selected-period breakdown. Previous period totals,
  category breakdown and the current per-currency financial position are shown
  separately. Current positions are explicitly not historical/category-filtered
  balances.
- Expected purchase margin is a position at the period end, not an additive
  chart flow. No market rates, inferred exchange conversions or unpriced
  mixed-currency asset totals are used.

Existing safeguards still reject unsupported linked redenomination or unsafe
historical replay. These require a distinct model/design review. No real
legacy database was migrated, and native non-Linux builds remain separate
verification gates.

## Workspace polish and localization

- Rounded, responsive balance summary; clearly separated historical estimates;
  consistent transaction form spacing, rounded interaction effects, and
  independent backup/integrity actions. Allocation choices identify the actual
  purchase with its date, cost, charge, applied credit and outstanding balance.
- Arabic (RTL), German, Spanish and French join Persian, English, Turkish and
  Kurmanji. All 297 catalog keys and interpolation tokens match the English
  catalogue; date-language preference is independent. Flutter native locale
  support follows the selected app language (English fallback for Kurmanji).
- Statement paging limits returned rows at the database, preserving exact
  running balance across hidden and backdated rows, including linked
  zero-posting events. Integer overflow falls back to the full exact BigInt
  reader. On one synthetic 20,001-operation Linux fixture, five unfiltered
  first-page queries took 135 ms rather than 286 ms previously. Search and
  page clamping are checked against the full reference reader; this is not
  a guarantee of a fixed speedup for every dataset or device.
- Both isolated test ledger copies were exported, restored into fresh
  directories, checked for integrity and compared row-for-row. Existing
  legacy transition and malformed backup tests passed. Real migration remains
  opt-in and requires reviewed opening balances.

## Independent Codex review follow-up

Four review findings were reproduced or verified from their source and fixed
without a schema migration:

- Reject reversal of a credit/allocation superseded by purchase cancellation.
  This protects realized margin and the validated ledger history; ordinary
  permitted reversals still work.
- Treat a newly entered comma as an explicit decimal attempt, retaining
  canonical decimal output. Comma-locale and explicitly grouped clipboard
  formats are parsed safely; ambiguous pastes are rejected. Precision errors
  remain visible instead of silently shifting the magnitude.
- Validate derived report values at the worker boundary, show localized range
  recovery messages, and keep account access working when a dashboard report
  is outside the supported range.
- Expose exact cancellation cost and charge for the selected history event,
  separately from cumulative remaining purchase values.

All 18 targeted regression tests passed, including real widget-level German
fractional entry, multiple cost-only cancellation details, range handling and
valid backup after rejection of an unsafe correction.

## Version 2.0.0

The app name is **Cash Lens** on its five native platforms without changing
application IDs or binary names. The settings About dialog shows the installed
version and developer's existing public links. The normal entry point is v2;
the old database remains intact, and legacy import explicitly requires the
owner to review opening balances. Desktop users can start v1 with
`--ledger-v1`; a legacy build can use `CASH_LENS_V2=false`. No automatic
conversion of historical transactions or currencies is performed.

## Verification

Linux x64, Flutter 3.47.7 / Dart 3.13.5: analyzer clean, 178 automated tests
passed (two optional external-fixture checks skipped by default and both
passed separately on each isolated test ledger copy), native Linux debug and 2.0.0+2 release builds successful (default v2 entry point),
release package metadata verified, and fresh launch on the existing isolated
test workspace preserved every ledger and all 33 operations. Synthetic report overview and chart captured
using the actual Flutter widgets. No other native platform builds are claimed.

## Version 2.0.1

- Account cards keep the menu in the header and align the balance row at the
  logical trailing edge in both RTL and LTR layouts.
- Transaction details permit editing only the title and optional description.
  Existing amounts, dates, categories, postings and financial reporting are
  preserved. Descriptions persist in backups.
- Opening an existing v2.0.0 ledger upgrades its schema atomically (1 to 2)
  after validating the prior schema. Older backups can be imported into a new
  book without modifying the source; keep a pre-upgrade backup for use with
  v2.0.0, which cannot open the new schema.
- Verification on macOS, Flutter 3.47.7 / Dart 3.13.5: analyzer clean, 182
  automated tests passed and three were skipped (two optional fixture checks
  and the Linux/Windows-only native window test). Signed iOS release
  2.0.1+3 built and ran on an iPhone 11; the in-place upgrade preserved
  all existing financial records. Device-specific signing and build settings
  are not part of this source patch.

## Version 2.0.2

Account statements display the original cost of a counterparty's own purchase
shares as a compact secondary amount when it differs from the charge. No
database migration, allocation, balance, or profit calculation changes are
needed. The bank's original debit remains unchanged. Page and search results
use the same historical cost as the full statement.

Verification on macOS with Flutter 3.47.7 / Dart 3.13.5: analyzer clean, 185
automated tests passed and three platform/fixture-specific tests skipped.
Signed iOS release 2.0.2+4 built and ran on iPhone 11; existing app data
was verified unchanged after the in-place update.

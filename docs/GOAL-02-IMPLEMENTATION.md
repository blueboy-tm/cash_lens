# Goal 02 — Isolated core implementation checkpoint

Branch: `feat/goal-02-financial-core`

Base: `1045915` (merged modern UI)

Status: **independent core and developer workbench implemented; normal app integration and legacy transition not yet performed.**

## Delivered

- `lib/logic/financial_core/money.dart`: exact integer minor-unit parsing and arithmetic; no binary floating-point monetary values. Supported precision 0–8 digits, bounded signed amount ±9,007,199,254,740,991 minor units, intermediate products/sums use BigInt, tie rounding away from zero.
- `ledger_schema.dart` and `ledger.dart`: a standalone SQLite file with an independent application ID/schema, per-currency balanced postings, atomic operations, separate owned/counterparty positions, preferred/default currencies, categories, opening balances and same-currency transfers (including split destinations). An existing non-ledger/v1 database is refused rather than modified.
- `ledger_settlement.dart`: optional cost/charge shares, variable markup, independent obligations, credit/advance/liability tracking, partial/manual/oldest-first allocations, actual payments, full and partial charge cancellation, independent merchant refund, return of unused credit. An ordinary loan uses the same transfer mechanism.
- `ledger_exchange.dart`: exact historical source/destination quantities, one operation with multiple destinations, historical valuation lots and linked basis, comparable FX gain/loss, optional actual fee paid from an owned account, dependency-aware linked corrections. No market rate, customer name, intermediary role, or commission is hardcoded.
- `ledger_reads.dart`: account/currency/category projections, per-currency owned/receivable/payable summaries, chronological account statements with derived running balance, operation/charge/allocation/FX details, SQLite and financial integrity audit.
- `tool/goal02_preview.dart`: separate Flutter developer workbench; editable sample fields operate on the actual in-memory core. No real database access, no calls to the existing app router, no production UI replacement. The displayed names and currencies are generic sample fixtures; the amounts are editable, and exchange rates derive from the entered amounts. None is a production business rule.

## Verified results

- Starting 10,000 units, cost 1,000, charge 1,050, agreed settlement 6,300,000 other units, actual conversion 1,070: final bank 10,070; charge margin 50; FX gain 20; total 70; both counterparty positions zero.
- Receiving 1,030 instead: total profit 30, FX loss 20.
- Two customers, one shared withdrawal, several intermediary deposits, same-currency and cross-currency split settlements, credit retained/reused, partial/full cancellation and actual merchant repayment, returned credit, linked corrections, and zero/negative margins.
- A file-backed ledger was closed and reopened during a cross-currency workflow; final value, exact stored rate and allocations survived. SQLite integrity and foreign key checks succeeded. An old-schema fixture was refused and remained byte-for-byte unchanged.
- Deterministic stress tests: 1,500 single-currency operations and a 300-event mixed trade/advance/FX/cancellation workload, with financial audit checks.
- 46 core tests, 54 previous app tests, and 2 additional interactive workbench tests. Normal Linux build and isolated v1 launch tested successfully; the alternate workbench has its own successful Linux debug build and two widget tests. Native mobile, Windows and macOS builds have not been performed in this checkpoint.

## Safe engineering defaults / remaining design work

- Single-currency use selects the first configured currency as the default; individual accounts may have another preferred currency, with one or more exact currency buckets. No mixed-currency total without an explicit valuation/reporting currency.
- Known historical valuation lots are consumed oldest first. A realized FX result is reported only against a comparable historical basis; an unpriced first conversion is not called profit. Cross-currency fees remain in their actual currencies, and same-currency fees reduce FX net exactly once. If rounding would discard a non-comparable historical basis, reject the operation rather than hide the loss.
- Simple owned-account postings allow historical dates, provided intermediate balances remain in range. Earlier edits across later counterparty allocations or FX basis activity are conservatively blocked until dependent operations are corrected. Automatic full historical replay and arbitrary dependency-changing edits are still pending.
- A correction reverses erroneous recorded postings and dependent profit/credit/basis state rather than deleting history. Actual cancellation does not fabricate a cash refund; unrecovered cancelled cost is separately reported until real reimbursement or an explicit future write-off decision. Reversing a cancellation itself requires a dedicated workflow, not a silent historical rewrite.
- The standalone synchronous SQLite module is not yet wired to the production Flutter BLoCs. Adopt a worker/isolate-backed repository when integrating, with explicit error/async UX, localized amount input, and production account/transaction pagination; keep the simple single-currency flow.
- Reporting currency and current display-rate policy, full archive/import v1 opening-balance transition, backup compatibility for the new ledger, and production rollout remain separate review gates. No real user financial database has been opened or migrated by this implementation.

## Run the development preview

```sh
flutter test test/financial_core
flutter run -d linux -t tool/goal02_preview.dart
```

The workbench opens a completely temporary in-memory ledger; closing/resetting it discards sample data. The normal `lib/main.dart` entry point remains the current v1 application.

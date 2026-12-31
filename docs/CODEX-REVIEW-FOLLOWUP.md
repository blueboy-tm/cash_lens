# Goal 2 — independent Codex review follow-up

> Historical development checkpoint. Version 2 now opens by default following
> maintainer approval; see [the current milestone](GOAL-02-OPERATIONS-REPORTS.md)
> and [README](../README.md). Actual legacy migration is still user-reviewed.

Reviewed the entire source and tests of the local Goal 2 checkout using an isolated, read-only Codex CLI session. No ledger/database, credentials, or personal files were included. The review returned seven high-severity findings, six medium-severity findings, four lower-severity observations and two unverified risks.

## Implemented and regression-tested

- Consistent owner-perspective receivable/payable/zero colors with textual meaning; responsive cards, wrapped controls, and unified scrolling on account statements. Verified narrow RTL (including enlarged text) and desktop layouts.
- Backup publication refuses existing paths; legacy export cannot target managed ledger/catalog/archive paths. Backup integrity validates expected schema and reconciles financial metadata, exchange legs, rates and profit events. Invalid input is rejected before publishing.
- Atomic posting and valuation checks prevent stranded FX basis, unrepresentable balance/delta values and invalid archived-account changes. Linked settlement reversals and backdated credit allocations are guarded.
- Rate lock of an existing ordinary receivable remains independent of receiving payment. A rate lock involving an open purchase obligation or advance is explicitly blocked rather than incorrectly realizing trade margin.
- Legacy running balances are derived in date/id order before filtering; self-transfers and invalid values are rejected; mobile backup sharing uses consistent SQLite snapshots.
- Amount input preserves invalid decimals for clear validation instead of silently changing amounts. Split purchase details identify the beneficiary and relevant currency. Transaction submission and detail operations prevent navigation during pending writes; request IDs remain stable.
- Localized operation labels are searchable. Reversed expenses use the actual sign of their financial effect. Exchange detail rates wrap instead of occupying a fixed trailing area. Screenshot harness already skips when required optional inputs are absent.

## Deliberately outstanding

- A rate-lock operation that changes the currency of an open purchase-linked obligation or existing advance is currently rejected. Supporting it needs preserved links and allocation/cancellation semantics; do not bypass the guard.
- Old v1 transactions have no reliable transfer identity. Historical legacy reporting can still classify transfer legs as income/expense. Do not guess links or mutate the old archive; v2 distinguishes transfers from income and expense.
- Exact exchanged amounts and effective historical rate are preserved. The *original entered quote* when a currency rounds remains a separate schema-evolution task; it should not replace the recorded effective rate.
- Native iOS dependency resolution and picker/share, Windows and macOS builds remain unverified. The iOS pod-lock discrepancy reported by Codex is not a confirmed build failure.
- This remains an isolated opt-in development build; no migration of real data, push or merge is authorized by this review.


## Final verification (Linux)

- Flutter analysis: no issues.
- Full automated suite: 134 tests passed.
- Separate enhanced schema and financial metadata audit on a consistent copy of the active synthetic test ledger: passed.
- Linux debug build with the v2 flag: successful.
- Restarted in the existing isolated test workspace after checkpointing all test ledgers and catalog; no production ledger was opened or modified.

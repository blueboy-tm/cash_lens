# Goal 02 — General-purpose financial core (design draft)

Status: **draft for maintainer review**. Based on master `1045915`. Decisions below reflect the agreed product behavior; table shapes, terminology, and implementation details are proposals until reviewed. No production schema, database, data migration, or UI is changed in this step.

## Purpose and guardrails

Cash Lens remains a simple general-purpose, offline-first financial app. A person who only registers income, expenses, and transfers in one currency sees a simple interface. Multi-currency accounts, counterparties, obligations, settlements, split purchases, and margins are optional capabilities using the same primitives. There is no hardcoded merchant, individual, exchange business, loan workflow, fixed commission, or exchange rate.

### Agreed behavior

- An account has a name, optional categorization, and one or more independent currency balances. A single-currency user does not need to configure additional currencies. Owned funds and counterparty positions are differentiated; an exchange intermediary is an ordinary counterparty/account, not a special entity.
- One real-world operation is submitted once. All of its related postings, allocations, and balance effects commit atomically. Editing/deleting a linked operation must not leave orphan postings; a real refund/cancellation has a traceable reversal, rather than pretending that money never moved.
- Balance is derived from postings. Opening balances are clearly marked and never count as income. Internal transfers and the principal of a debt or advance are not income or expenses.
- Each currency has an immutable precision once used. Amounts are signed integer minor units; rates are derived from exact source and destination quantities. A historical operation is never recalculated using today's exchange rate.
- Categories are optional, customizable, and reporting-only.
- Variable margins can be entered as a percentage of cost, a fixed margin, or a selling price. Zero and negative margins are valid. Unsettled margin is expected; settled margin is realized proportionally. FX gain/loss is distinct and realized only when a comparable historical basis is actually settled or converted.
- Counterparty balances can switch between receivable and payable/credit. Prepayments do not count as income. Payments or credit can allocate to multiple obligations, defaulting to the oldest valid open obligations in the applicable currency, with explicit manual allocation possible. Excess remains unapplied credit.
- A real bank withdrawal can fund multiple beneficiary shares, each with its own margin and settlement. A counterparty can receive and make several payments in different currencies and settle into multiple destinations.
- Legacy history remains accessible read-only later; the active new ledger starts from verified opening funds and unsettled positions, not by guessing links between thousands of old transfers. Prior profit/loss remains in the legacy archive.

## Proposed domain model

The current v1 Drift database has `account` and `txn`, a `personal` flag, floating point amounts, and stored running balances. The new core should be built and tested separately before any migration or replacement is considered.

| Concept | Proposed minimum fields / relationship |
|---|---|
| Currency | stable id/code, name/symbol, minor-unit exponent; optional default for new accounts; e.g., user-defined unit as required |
| Account | id, name, ownership classification (owned funds vs. counterparty position), optional category/description, archived status |
| Account balance bucket | (account id, currency id) unique; implicit/explicit bucket opened when that currency is first used. No persisted editable balance |
| Category | id, name, optional parent/group, archived status; does not control monetary balance |
| Operation | id, effective date, stable creation order, label/notes, optional category, optional referenced/reversed operation; logical grouping of postings |
| Posting | id, operation id, balance bucket or internal accounting bucket, currency, signed integer amount, optional category or split share reference; nonzero and immutable after posting except through an atomic correction/reversal service |
| Exchange legs | operation id, exact source/destination currency and quantities, optional fee posting, applicable historical valuation/basis reference; rate derived, never floating-point ledger amount |
| Obligation | id, source operation/share, counterparty bucket, outstanding amount derived from original charge and allocation/reversal entries; optional agreed cost/sale/margin data |
| Allocation | id, payment/credit source reference, obligation id, exact amount in obligation currency; for cross-currency settlement, exact amounts and exchange/basis relationship; reversal link |
| Split share | id, source operation, amount/cost attributed to one counterparty, optional charge/margin; all funded shares reconcile to actual bank withdrawal (or other explicit expense share) |

This is a logical model, not a final SQL diff. Obligations and split shares are optional metadata on generic ledger operations, not separate cash balance systems. A counterparty is an account with signed positions; no dedicated code path for a particular profession or role. All derived views use the same posted facts.

### Suggested ledger invariants

- Use integer minor units throughout input parsing, persistence, calculations and reports; reject amount/exponent combinations and arithmetic outside the supported range. If a percentage produces fractional minor units, apply an explicit rounding policy once and store the resulting amount. Never silently make a split total differ: assign the residual explicitly and deterministically.
- Treat positive owned positions as funds and positive counterparty positions as receivables; negative counterparty positions mean an amount owed or credit held for them. Do not sum different currencies as if they were the same unit.
- Proposed underlying journal: each operation has balanced postings **per currency**, using internal opening, category/income/expense and conversion-clearing buckets as needed. Internal buckets are not user-visible accounts or extra cash movements. An exchange consists of two balanced currency legs, linked by one operation and exact quantities. Financial reports classify opening/internal moves separately from genuine economic gain/loss.
- Owned bank balances and counterparty positions derive from the relevant postings only. Never create a second bank entry merely to show a margin or settlement. Quantity balance and economic valuation are different dimensions.
- Allocation is atomic, cannot apply more than the available credit or outstanding obligation, and never allocates directly across currencies without explicit conversion quantities. Allocation against an already-recorded credit changes obligation attribution, not the actual bank balance again.
- Historical valuation needed for FX profit should travel with the relevant settlement funds. If a comparable historical basis is unavailable, present the actual exchanged amounts without inventing a gain. A change to a current display rate changes valuation, not historical postings.
- Loss, fee, shortfall, discount, overpayment and refund are distinct real economic events or corrections, never hidden zeroing transfers. A bank refund exists only when funds actually return.
- Use foreign keys, transaction boundaries, stable ordering, and idempotency safeguards; no partial operation may survive failure. Archive accounts/categories with history rather than silently deleting dependent data. Correcting an older posting recomputes derived balances, allocations and reports; cancellation/actual cash refund retains audit history.

### Profit and settlement rule

Cost and agreed charge are recorded separately on generic charge/share metadata. Expected margin = charge less attributed cost in the comparable currency. Each allocation releases the proportional margin into the realized report; use cumulative integer calculations so final allocation realizes the exact total (including rounding residual). Reversing an allocation reverses its realized margin; cancelling a charge reverses its outstanding/realized components as appropriate. FX profit is separate: received value less historical comparable valuation at the point of actual conversion, net of applicable fees. A new advance or repayment is a liability/credit movement, not margin.

## Acceptance scenarios (synthetic, no personal data)

All amounts below are human-readable units; persisted values use the currency's configured minor-unit exponent.

### A. Simple single-currency account
1. Open an owned account with 10,000 units. Opening balance is 10,000; reported income and expense are zero.
2. Record genuine income 500 and expense 100, optionally choose a custom category. Balance 10,400; income 500; expense 100.
3. Transfer 400 to another owned account: two linked visible postings, one operation. Combined owned balance unchanged. Failure of either posting leaves both unchanged.

### B. Purchase, variable margin, two exchange rates
1. Owned bank starts at 10,000 X; buy goods for a counterparty at cost 1,000 X, charge 1,050 X (5%). Bank 9,000 X, counterparty receivable 1,050 X, expected margin 50 X.
2. Counterparty pays 6,300,000 Y to an ordinary intermediary at agreed 6,000 Y/X. Counterparty receivable zero; intermediary position 6,300,000 Y, with historical comparable basis 1,050 X. Margin 50 X realized. Bank remains 9,000 X.
3. Convert/settle the intermediary position into owned bank at the actual exchange, receiving 1,070 X. Intermediary position zero; bank 10,070 X; sales/service margin 50 X and FX gain 20 X; total profit 70 X, no open receivable/payable.
4. Repeat receiving only 1,030 X instead: bank 10,030 X, margin 50 X, FX loss 20 X; total profit 30 X. Both counterparty positions zero. Later indicative exchange-rate changes do not rewrite either result.
5. Repeat with direct bank settlement or a different intermediary; no special-case behavior.

### C. One withdrawal, multiple beneficiaries
A single 10,000 X withdrawal funds 8,000 X for A and 2,000 X for B. Charge A 8,400 (5%) and B 2,200 (10%). Actual bank movement is exactly -10,000 X once; A and B receivables are independent. Partial payment by A cannot affect B. Editing or failure must preserve the total and consistency of every share.

### D. Advance, subsequent purchase, cancellation and refund
1. Counterparty credits 1,500 X into an owned account (directly or after conversion through any ordinary account). Owned funds +1,500 X, counterparty position -1,500 X, reported income zero.
2. Buy for cost 1,000 X and charge 1,050 X. Allocate existing credit: counterparty position -450 X; margin 50 X is realized, not an extra transfer.
3. Cancel the completed charge: reverse the charge and allocation, reverse the associated profit, and restore 1,500 X counterparty credit. Record any actual merchant refund independently and only upon receipt; do not assert a refund happened. If merchant refunds 1,000 X, owned funds return to their pre-purchase amount.
4. Either retain 1,500 X credit for later use, or return it with an actual bank payment. On full refund and full merchant reimbursement, balances and realized margin return to the original state. No histories vanish.
5. Test partial cancellation, incomplete merchant refund, and cancellation before payment; no false money movements or invalid remaining allocations.

### E. Partial, combined, manual and multi-destination settlement
Two obligations of 300 and 700 X. Payment 600 X defaults to oldest first: first closed, second has 400 outstanding, margin realized proportionally. Manual selection of second only leaves first open and second 100 open. Receive a further 500 X: close the remaining obligation(s) and retain excess as counterparty credit. No automatic cross-currency allocation. Repeat intermediary collecting from unrelated counterparties and then settling part to bank and part to owned cash; exact balances and no duplicated income.

### F. General safety, precision and reporting
- Multiple currencies under one account, default currency, no accidental mixed sums; 10.50 X with exponent 2 persists as integer 1050.
- Repeated small amounts and splits reconcile exactly. Test rounding, zero/negative margin, supported integer bounds and overflow rejection.
- A late failure reverses all postings/obligations/allocations atomically; test same-account transfer validation, invalid currencies, over-allocation, duplicate submissions, deleted/archived references.
- Same-day operation order stable; edits and date boundaries yield correct reports. Opening principal and internal transfers excluded from income/expense; profit from actual allocated margin separated from FX gain/loss.
- The legacy database and backups remain unchanged throughout core testing. Future transition requires a verified opening-balance snapshot, archive access, rollback and integrity tests.

## Implementation sequence (proposed)

1. Review this draft and settle outstanding decisions below. Create a separate core module behind the existing app, using synthetic in-memory and file-backed fixtures.
2. Implement currency, account/buckets, operation/posting, exact arithmetic, invariants and reports for single-currency use first; test atomic transfer and opening balances.
3. Add multi-currency linked conversion, obligations, allocations/credit, split shares, margin and reversal rules; run scenarios B–F and failure tests.
4. Connect existing UX incrementally only after core tests pass. Preserve simple single-currency input and allow fast prefilled optional details; no forced business fields.
5. Design explicit v1 read-only archive + opening balance transition separately; no production schema migration or live data changes without review.

## Open for technical approval

- Is the proposed per-currency balanced journal acceptable as the underlying implementation? It is hidden from normal users.
- Choose reporting currency and valuation/basis/lot matching across multiple intermediary deposits; explicit settlement references when known, otherwise a deterministic policy (proposed oldest comparable available basis first). Current valuation rate source is a later decision.
- Choose per-currency input precision defaults, rounding tie rule, and supported integer range. Existing currencies cannot change precision after posting.
- Agree correction vs. reversal rules for historical edits with dependent settlements, and whether explicit write-off/discount type is needed. Prefer preserving linked audit history and reject invalid dependent edits unless reversed/reallocated in one transaction.
- Define exact UX labels (receivable/payable/credit and expected/realized/FX margin) and report allocation behavior for partial cross-currency payments after core model review.


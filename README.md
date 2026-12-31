# Cash Lens

Cash Lens is an offline-first, cross-platform accounting app by
[Arshia Eihami](https://github.com/blueboy-tm).

## Version 2

- Independent books, multiple currencies, accounts and counterparties.
- Purchases with split shares, realized/expected margin, payments and
  retained credit, partial cancellation and actual refunds.
- Exact exchange operations with historical rates and optional fees.
- Per-currency reports, date and category filters, charts and statement pages.
- Verified backups, recoverable book trash, eight interface languages, and
  light/dark/system themes.

The v2 workspace opens by default. It uses a separate ledger and does **not**
modify or automatically migrate a version-1 database. To bring in older data,
choose the explicit legacy import and review currency, account type and opening
balances; history is kept in a read-only archive. Existing v2 books stay
independent. For desktop troubleshooting, pass `--ledger-v1` to launch the
legacy interface; a separate legacy build may use `--dart-define=CASH_LENS_V2=false`.

## Build and test

Use a recent Flutter SDK.

```sh
flutter pub get
flutter analyze
flutter test
flutter build linux --release
```

Native project targets: Linux, Windows, macOS, Android and iOS. The integrated
v2 workflow has been verified on Linux and with automated tests; native
non-Linux builds and real migration remain separate validation steps.

Developer: Arshia Eihami · [GitHub](https://github.com/blueboy-tm) ·
[Telegram](https://t.me/blueboy_tm)

See [CONTRIBUTING.md](CONTRIBUTING.md) for contribution guidance and
[Goal 2 operations and reports](docs/GOAL-02-OPERATIONS-REPORTS.md) for details.

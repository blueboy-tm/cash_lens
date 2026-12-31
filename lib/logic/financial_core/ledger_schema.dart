// A deliberately separate schema: never run on the v1 Cash Lens database.
const financialApplicationId = 1129072178; // "CLG2"
const financialSchemaVersion = 2;
const priorFinancialSchemaVersion = 1;
const operationDescriptionSchema = """
  CREATE TABLE operation_description (
    operation_id INTEGER PRIMARY KEY REFERENCES operation(id),
    description TEXT NOT NULL
  )
  """;

const financialSchema = <String>[
  '''
  CREATE TABLE currency (
    code TEXT PRIMARY KEY NOT NULL,
    name TEXT NOT NULL,
    exponent INTEGER NOT NULL CHECK(exponent BETWEEN 0 AND 8)
  )
  ''',
  '''
  CREATE TABLE ledger_config (
    id INTEGER PRIMARY KEY CHECK(id=1),
    default_currency TEXT REFERENCES currency(code)
  )
  ''',
  'INSERT INTO ledger_config(id) VALUES (1)',
  '''
  CREATE TABLE ledger_account (
    id INTEGER PRIMARY KEY,
    name TEXT NOT NULL,
    kind TEXT NOT NULL CHECK(kind IN ('owned', 'counterparty')),
    default_currency TEXT REFERENCES currency(code),
    category_id INTEGER REFERENCES category(id),
    archived INTEGER NOT NULL DEFAULT 0 CHECK(archived IN (0,1))
  )
  ''',
  '''
  CREATE TABLE category (
    id INTEGER PRIMARY KEY,
    name TEXT NOT NULL,
    archived INTEGER NOT NULL DEFAULT 0 CHECK(archived IN (0,1))
  )
  ''',
  '''
  CREATE TABLE bucket (
    id INTEGER PRIMARY KEY,
    account_id INTEGER NOT NULL REFERENCES ledger_account(id),
    currency TEXT NOT NULL REFERENCES currency(code),
    UNIQUE(account_id, currency),
    UNIQUE(id, currency)
  )
  ''',
  '''
  CREATE TABLE operation (
    id INTEGER PRIMARY KEY,
    request_id TEXT NOT NULL UNIQUE,
    kind TEXT NOT NULL,
    effective_ms INTEGER NOT NULL,
    label TEXT NOT NULL,
    category_id INTEGER REFERENCES category(id),
    reverses_id INTEGER UNIQUE REFERENCES operation(id)
  )
  ''',
  '''
  CREATE TABLE posting (
    id INTEGER PRIMARY KEY,
    operation_id INTEGER NOT NULL REFERENCES operation(id),
    bucket_id INTEGER,
    internal_role TEXT CHECK(internal_role IN ('opening','income','expense','conversion','tradeCost','tradeCharge','fxFee')),
    currency TEXT NOT NULL REFERENCES currency(code),
    amount INTEGER NOT NULL CHECK(typeof(amount) = 'integer' AND amount != 0 AND amount BETWEEN -9007199254740991 AND 9007199254740991),
    CHECK ((bucket_id IS NULL) <> (internal_role IS NULL)),
    FOREIGN KEY(bucket_id, currency) REFERENCES bucket(id, currency)
  )
  ''',
  operationDescriptionSchema,
  'CREATE INDEX posting_bucket_idx ON posting(bucket_id, operation_id)',
  'CREATE INDEX operation_date_idx ON operation(effective_ms,id)',
  '''
  CREATE TABLE exchange_leg (
    id INTEGER PRIMARY KEY,
    operation_id INTEGER NOT NULL REFERENCES operation(id),
    source_bucket INTEGER NOT NULL REFERENCES bucket(id),
    destination_bucket INTEGER NOT NULL REFERENCES bucket(id),
    source_minor INTEGER NOT NULL CHECK(source_minor > 0),
    destination_minor INTEGER NOT NULL CHECK(destination_minor > 0)
  )
  ''',
  'CREATE INDEX exchange_operation_idx ON exchange_leg(operation_id,id)',
  '''
  CREATE TABLE obligation (
    id INTEGER PRIMARY KEY,
    operation_id INTEGER NOT NULL REFERENCES operation(id),
    bucket_id INTEGER NOT NULL REFERENCES bucket(id),
    cost_bucket INTEGER NOT NULL REFERENCES bucket(id),
    cost_minor INTEGER NOT NULL CHECK(cost_minor >= 0),
    charge_minor INTEGER NOT NULL CHECK(charge_minor >= 0),
    cancelled_by INTEGER REFERENCES operation(id),
    corrected_by INTEGER REFERENCES operation(id),
    CHECK(cancelled_by IS NULL OR corrected_by IS NULL)
  )
  ''',
  'CREATE INDEX obligation_bucket_idx ON obligation(bucket_id, operation_id)',
  '''
  CREATE TABLE charge_cancellation (
    operation_id INTEGER PRIMARY KEY REFERENCES operation(id),
    obligation_id INTEGER NOT NULL REFERENCES obligation(id),
    cost_minor INTEGER NOT NULL CHECK(cost_minor >= 0),
    charge_minor INTEGER NOT NULL CHECK(charge_minor >= 0),
    CHECK(cost_minor > 0 OR charge_minor > 0)
  )
  ''',
  '''
  CREATE TABLE credit (
    id INTEGER PRIMARY KEY,
    operation_id INTEGER NOT NULL REFERENCES operation(id),
    bucket_id INTEGER NOT NULL REFERENCES bucket(id),
    amount INTEGER NOT NULL CHECK(amount > 0),
    reversed_by INTEGER REFERENCES operation(id)
  )
  ''',
  'CREATE INDEX credit_bucket_idx ON credit(bucket_id,operation_id)',
  '''
  CREATE TABLE allocation (
    id INTEGER PRIMARY KEY,
    operation_id INTEGER NOT NULL REFERENCES operation(id),
    credit_id INTEGER NOT NULL REFERENCES credit(id),
    obligation_id INTEGER NOT NULL REFERENCES obligation(id),
    amount INTEGER NOT NULL CHECK(amount > 0),
    margin INTEGER NOT NULL,
    reversed_by INTEGER REFERENCES operation(id)
  )
  ''',
  'CREATE INDEX allocation_credit_idx ON allocation(credit_id)',
  'CREATE INDEX allocation_obligation_idx ON allocation(obligation_id)',
  '''
  CREATE TABLE credit_use (
    id INTEGER PRIMARY KEY,
    operation_id INTEGER NOT NULL REFERENCES operation(id),
    credit_id INTEGER NOT NULL REFERENCES credit(id),
    amount INTEGER NOT NULL CHECK(amount > 0),
    reversed_by INTEGER REFERENCES operation(id)
  )
  ''',
  '''
  CREATE TABLE merchant_refund (
    operation_id INTEGER PRIMARY KEY REFERENCES operation(id),
    obligation_id INTEGER NOT NULL REFERENCES obligation(id),
    amount INTEGER NOT NULL CHECK(amount > 0),
    reversed_by INTEGER REFERENCES operation(id)
  )
  ''',
  '''
  CREATE TABLE valuation_lot (
    id INTEGER PRIMARY KEY,
    operation_id INTEGER NOT NULL REFERENCES operation(id),
    bucket_id INTEGER NOT NULL REFERENCES bucket(id),
    quantity INTEGER NOT NULL CHECK(quantity > 0),
    basis_currency TEXT NOT NULL REFERENCES currency(code),
    basis_minor INTEGER NOT NULL CHECK(basis_minor >= 0),
    reversed_by INTEGER REFERENCES operation(id)
  )
  ''',
  'CREATE INDEX valuation_bucket_idx ON valuation_lot(bucket_id, operation_id)',
  '''
  CREATE TABLE lot_use (
    id INTEGER PRIMARY KEY,
    operation_id INTEGER NOT NULL REFERENCES operation(id),
    lot_id INTEGER NOT NULL REFERENCES valuation_lot(id),
    quantity INTEGER NOT NULL CHECK(quantity > 0),
    basis_minor INTEGER NOT NULL CHECK(basis_minor >= 0),
    reversed_by INTEGER REFERENCES operation(id)
  )
  ''',
  '''
  CREATE TABLE profit_event (
    id INTEGER PRIMARY KEY,
    operation_id INTEGER NOT NULL REFERENCES operation(id),
    currency TEXT NOT NULL REFERENCES currency(code),
    kind TEXT NOT NULL CHECK(kind IN ('margin','fx')),
    category_id INTEGER REFERENCES category(id),
    amount INTEGER NOT NULL CHECK(amount != 0)
  )
  ''',
];

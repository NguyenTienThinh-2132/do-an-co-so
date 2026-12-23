// Live regression against a migrated local PostgreSQL instance, using one new book.
import 'reflect-metadata';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { Test } from '@nestjs/testing';
import { PrismaPg } from '@prisma/adapter-pg';
import pg from 'pg';
import { AppModule } from '../dist/app.module.js';
import { PrismaService } from '../dist/prisma/prisma.service.js';
import { PrismaClient } from '../dist/generated/prisma/client.js';

const target = new URL(process.env.DATABASE_URL);
assert.equal(target.protocol, 'postgresql:');
assert.equal(target.hostname, '127.0.0.1');
assert.ok(['5432', '5433'].includes(target.port));
assert.match(target.pathname, /^\/finai_(?:tv3_demo|tv3_qa_[a-f0-9]{32})$/);

const book = randomUUID();
process.env.FINAI_FINANCE_BOOK_ID = book;
const sql = new pg.Client({ connectionString: target.href });
const prisma = new PrismaClient({ adapter: new PrismaPg({ connectionString: target.href }) });
await sql.connect();
let app;
let checks = 0;

const day = '2026-11-26';
const invoiceHint = 'f'.repeat(64);
const receipt = (digit, date = day) => ({
  kind: 'receipt',
  key: digit.repeat(64),
  day: date,
  timeKnown: false,
});
const bank = (id) => ({ kind: 'bank', key: id, day, timeKnown: true });
const evidenceBody = (amount, sources, date = day, includeNearby = false) => ({
  amount: String(amount),
  day: date,
  includeNearby,
  evidence: sources,
});
const command = (input, extras = {}) => ({
  ...input,
  expense: {
    title: 'Khoản chi kiểm thử',
    category: 'food',
    occurredAt: '2026-11-25T17:05:00Z',
    jarId: null,
    note: null,
  },
  targetId: null,
  reviewedIds: [],
  ...extras,
});

try {
  const module = await Test.createTestingModule({ imports: [AppModule] })
    .overrideProvider(PrismaService)
    .useValue(new PrismaService(prisma))
    .compile();
  app = module.createNestApplication({ logger: false });
  await app.listen(0, '127.0.0.1');
  const url = (await app.getUrl()) + '/finance/';
  async function request(path, body, key) {
    const response = await fetch(url + path, {
      method: body ? 'POST' : 'GET',
      headers: {
        'Content-Type': 'application/json',
        ...(key ? { 'Idempotency-Key': key } : {}),
      },
      ...(body ? { body: JSON.stringify(body) } : {}),
    });
    return { status: response.status, body: await response.json() };
  }
  async function expectRequest(status, ...args) {
    const response = await request(...args);
    assert.equal(response.status, status, JSON.stringify(response.body));
    checks += 1;
    return response.body;
  }
  const jars = await expectRequest(200, 'jars');
  await sql.query(
    'UPDATE finance_books SET opening_balance_vnd = 1000000 WHERE id = $1',
    [book],
  );
  await expectRequest(
    201,
    'allocations',
    {
      expectedRevision: jars.revision,
      amount: '200000',
    },
    'fixture-allocation',
  );

  // Receipt first, then bank. Retry and exact same file share the original debit.
  const receiptFirst = command(
    evidenceBody(85000, [{ ...receipt('a'), invoiceHint }]),
  );
  receiptFirst.expense.jarId = jars.jars.find(
    (j) => j.default && j.style === 'home',
  ).id;
  const first = await expectRequest(
    201,
    'expense-reconciliation',
    receiptFirst,
    'first',
  );
  assert.equal(first.resolution, 'created');
  assert.deepEqual(
    await expectRequest(201, 'expense-reconciliation', receiptFirst, 'first'),
    first,
  );
  assert.equal(
    (
      await expectRequest(
        201,
        'expense-reconciliation',
        receiptFirst,
        'file-reused',
      )
    ).resolution,
    'alreadyRecorded',
  );
  const bankLater = evidenceBody(85000, [bank('same-bank')]);
  const found = await expectRequest(201, 'expense-matches', bankLater);
  assert.equal(found.matches[0].id, first.id);
  await expectRequest(
    409,
    'expense-reconciliation',
    command(bankLater),
    'newly-duplicated',
  );
  const linked = await expectRequest(
    201,
    'expense-reconciliation',
    command(bankLater, { targetId: first.id }),
    'linked',
  );
  assert.equal(linked.resolution, 'linked');
  assert.equal(linked.id, first.id);
  const replay = await expectRequest(201, 'expense-matches', bankLater);
  assert.equal(replay.linked.id, first.id);
  const photographedAgain = evidenceBody(
    85000,
    [{ ...receipt('d', '2026-11-18'), invoiceHint }],
    '2026-11-18',
  );
  const invoiceMatch = await expectRequest(
    201,
    'expense-matches',
    photographedAgain,
  );
  assert.equal(invoiceMatch.linked, null);
  assert.equal(invoiceMatch.matches[0].id, first.id);

  // Bank first, then receipt on the previous invoice day. Preserve accounting time.
  const bankFirst = await expectRequest(
    201,
    'expense-reconciliation',
    command(evidenceBody(31000, [bank('bank-first')])),
    'bank-first',
  );
  const receiptLater = evidenceBody(
    31000,
    [receipt('b', '2026-11-25')],
    '2026-11-25',
  );
  assert.equal(
    (await expectRequest(201, 'expense-matches', receiptLater)).matches.length,
    0,
  );
  const widened = { ...receiptLater, includeNearby: true };
  assert.equal(
    (await expectRequest(201, 'expense-matches', widened)).matches[0].id,
    bankFirst.id,
  );
  const withReceipt = await expectRequest(
    201,
    'expense-reconciliation',
    command(widened, { targetId: bankFirst.id }),
    'receipt-link',
  );
  assert.equal(withReceipt.occurredAt, bankFirst.occurredAt);

  // Two distinct purchases with the same amount/day require explicit review.
  const other = command(evidenceBody(85000, [receipt('c')]), {
    reviewedIds: [first.id],
  });
  const separate = await expectRequest(
    201,
    'expense-reconciliation',
    other,
    'distinct',
  );
  assert.notEqual(separate.id, first.id);

  // Both clients saw no match. Lock and recheck leave one accepted write.
  const race = await Promise.all([
    request(
      'expense-reconciliation',
      command(evidenceBody(45000, [receipt('d')])),
      'race-receipt',
    ),
    request(
      'expense-reconciliation',
      command(evidenceBody(45000, [bank('race-bank')])),
      'race-bank',
    ),
  ]);
  assert.deepEqual(race.map((result) => result.status).sort(), [201, 409]);
  assert.equal(
    race.find((result) => result.status === 409).body.code,
    'expense_matches_changed',
  );
  checks += 2;

  // Confirming both pending sources in one intent records both atomically.
  const pair = command(evidenceBody(20000, [receipt('e'), bank('inbox-pair')]));
  const pairResult = await expectRequest(
    201,
    'expense-reconciliation',
    pair,
    'pair',
  );
  const count = await sql.query(
    'SELECT count(*)::int AS sources FROM finance_transaction_sources WHERE book_id = $1 AND transaction_id = $2',
    [book, pairResult.id],
  );
  assert.equal(count.rows[0].sources, 2);
  await expectRequest(
    400,
    'expense-reconciliation',
    command(evidenceBody(2000000, [receipt('f')])),
    'not-enough',
  );
  const afterFailure = await expectRequest(
    201,
    'expense-matches',
    evidenceBody(2000000, [receipt('f')]),
  );
  assert.equal(afterFailure.linked, null);
  const end = await expectRequest(
    200,
    'overview?start=2026-11-01T00:00:00Z&end=2026-12-01T00:00:00Z',
  );
  assert.equal(end.transactions.length, 5);
  assert.equal(end.expense, '266000');
  assert.equal(end.balance, '734000');
  assert.deepEqual(
    end.transactions
      .find((t) => t.id === bankFirst.id)
      .sources.filter((source) => source.kind === 'receipt'),
    [{ kind: 'receipt', day: '2026-11-25' }],
  );
  const jarsAfter = await expectRequest(200, 'jars');
  assert.equal(
    jarsAfter.jars.find((j) => j.id === receiptFirst.expense.jarId).spent,
    '85000',
  );

  // Preserve the original debit when upgrading a draft from the old TV3 path.
  const oldDraft = command(evidenceBody(17000, [bank('legacy-draft')]));
  const legacyPayload = { ...oldDraft.expense, amount: oldDraft.amount };
  const legacy = await expectRequest(201, 'expenses', legacyPayload, 'bank:legacy-draft');
  const legacyMatch = await expectRequest(201, 'expense-matches', oldDraft);
  assert.equal(legacyMatch.linked.id, legacy.id);
  const upgraded = await expectRequest(201, 'expense-reconciliation', oldDraft, 'upgrade-draft');
  assert.equal(upgraded.id, legacy.id);
  assert.deepEqual(await expectRequest(201, 'expenses', legacyPayload, 'bank:legacy-draft'), legacy);

  // An earlier OCR reconciliation also wins against a client using the old path.
  const reused = await expectRequest(
    201, 'expenses', { ...pair.expense, amount: pair.amount }, 'bank:inbox-pair',
  );
  assert.equal(reused.id, pairResult.id);
  const merged = await expectRequest(
    200, 'overview?start=2026-11-01T00:00:00Z&end=2026-12-01T00:00:00Z',
  );
  assert.equal(merged.transactions.length, 6);
  assert.equal(merged.expense, '283000');
  console.log({
    httpChecks: checks,
    actualPostgres: true,
    totalDebits: merged.transactions.length,
  });
} finally {
  if (app) await app.close();
  await sql.query(
    'DELETE FROM finance_transaction_sources WHERE book_id = $1',
    [book],
  );
  await sql.query('DELETE FROM finance_requests WHERE book_id = $1', [book]);
  await sql.query(
    'DELETE FROM finance_allocation_items WHERE allocation_id IN (SELECT id FROM finance_allocations WHERE book_id = $1)',
    [book],
  );
  await sql.query('DELETE FROM finance_allocations WHERE book_id = $1', [book]);
  await sql.query('DELETE FROM finance_transactions WHERE book_id = $1', [
    book,
  ]);
  await sql.query('DELETE FROM finance_jars WHERE book_id = $1', [book]);
  await sql.query('DELETE FROM finance_books WHERE id = $1', [book]);
  await sql.end();
}

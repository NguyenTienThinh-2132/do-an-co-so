// Run against a copied database from vn.edu.finai.finai.tv3qa only.
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { basename } from 'node:path';
import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';

const file = process.argv[2];
assert.equal(basename(file ?? ''), 'finai-tv3-qa-inbox.sqlite');
const sample = JSON.parse(readFileSync(new URL('../test/fixtures/native_inbox/tpbank_redacted.json', import.meta.url)));
const native = new DatabaseSync(file);
const now = new Date();
const title = new Intl.DateTimeFormat('en-GB', {
  timeZone: 'Asia/Ho_Chi_Minh', day: '2-digit', month: '2-digit', year: '2-digit',
  hour: '2-digit', minute: '2-digit', hourCycle: 'h23',
}).format(now).replace(', ', ';');
const count = native.prepare('SELECT count(*) AS n FROM bank_drafts').get().n;
assert.equal(count, 0, 'Use a fresh QA inbox or a fresh fixture key');
const insert = native.prepare('INSERT INTO inbox(id, source_key, payload, kind, created_at) VALUES (?,?,?,?,?)');
native.exec('BEGIN');
try {
  for (const [slot, source, money] of [
    ['expense-a', 'qa-expense', '-75.000'],
    ['expense-b', 'qa-expense', '-75.000'],
    ['skip', 'qa-skip', '-10.000'],
    ['income', 'qa-income', '+35.000'],
  ]) {
    const id = randomUUID();
    const event = {
      id, kind: 'bankNotification', receivedAt: now.getTime(),
      data: {
        bankId: sample.bankId, bankName: 'TPBank', title: '(TPBank): ' + title,
        text: sample.text.replace('-75.000', money), sourceKey: source,
        postedAt: now.getTime(), identityVerification: 'labelOnly',
      },
    };
    insert.run(id, 'fixture:' + slot, JSON.stringify(event), event.kind, event.receivedAt);
  }
  native.exec('COMMIT');
} catch (error) {
  native.exec('ROLLBACK');
  throw error;
} finally {
  native.close();
}
console.log('QA fixture: 4 pending rows, 3 source keys');

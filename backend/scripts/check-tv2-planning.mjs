// Creates and removes only its own isolated PostgreSQL database.
import 'reflect-metadata';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFileSync, readdirSync } from 'node:fs';
import pg from 'pg';
import { Module } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import { PrismaPg } from '@prisma/adapter-pg';
import { PrismaClient } from '../dist/generated/prisma/client.js';
import { PrismaService } from '../dist/prisma/prisma.service.js';
import { FinanceController } from '../dist/finance/finance.controller.js';
import { FinanceService } from '../dist/finance/finance.service.js';
import { goalProgress } from '../dist/finance/planning.rules.js';

const config = JSON.parse(readFileSync('.env.native-cluster.json', 'utf8'));
assert.equal(config.port, 5433);
const options = {
  host: '127.0.0.1', port: 5433, user: config.adminUser, password: config.adminPassword,
};
const name = 'finai_tv2_test_' + randomUUID().replaceAll('-', '');
const admin = new pg.Client({ ...options, database: 'postgres' });
const sql = new pg.Client({ ...options, database: name });
const prisma = new PrismaClient({ adapter: new PrismaPg({ ...options, database: name }) });
const bookId = randomUUID(), jarId = randomUUID(), oldId = randomUUID();
const start = '2026-11-30T17:00:00Z', end = '2026-12-31T17:00:00Z';
const query = new URLSearchParams({ month: '2026-12', start, end });
let app, base, checks = 0, created = false;
async function api(method, path, body, key, status = method === 'POST' ? 201 : 200) {
  const response = await fetch(base + '/finance/' + path, {
    method, headers: { 'Content-Type': 'application/json', ...(key ? { 'Idempotency-Key': key } : {}) },
    ...(body ? { body: JSON.stringify(body) } : {}),
  });
  const data = await response.json();
  assert.equal(response.status, status, JSON.stringify(data));
  checks++;
  return data;
}
const read = () => api('GET', 'planning?' + query);
const overview = () => api('GET', 'overview?' + query);
const find = (data, id = jarId) => data.jars.find(jar => jar.id === id);
await admin.connect();
try {
  await admin.query('CREATE DATABASE "' + name + '"');
  created = true;
  await sql.connect();
  const migrations = readdirSync('prisma/migrations', { withFileTypes: true })
    .filter(entry => entry.isDirectory()).map(entry => entry.name).sort();
  const migrate = name => sql.query(readFileSync('prisma/migrations/' + name + '/migration.sql', 'utf8'));
  for (const migration of migrations.slice(0, -1)) await migrate(migration);
  await sql.query('INSERT INTO finance_books(id, opening_balance_vnd, budget_vnd, updated_at) VALUES ($1,10000,300,now())', [bookId]);
  await sql.query("INSERT INTO finance_jars(id, book_id, default_code, title, normalized_title, style_key, allocation_bps) VALUES ($1,$2,'existing','Old jar','old jar','home',10000)", [jarId, bookId]);
  await sql.query("INSERT INTO finance_transactions(id,book_id,jar_id,title,amount_vnd,category,occurred_at) VALUES ($1,$2,$3,'Old entry',-79,'other',$4)", [oldId, bookId, jarId, start]);
  await migrate(migrations.at(-1));
  const legacy = (await sql.query('SELECT amount_vnd, planned_id FROM finance_transactions WHERE id=$1', [oldId])).rows[0];
  assert.deepEqual(legacy, {amount_vnd: '-79', planned_id: null});
  assert.equal((await sql.query('SELECT budget_vnd FROM finance_books WHERE id=$1', [bookId])).rows[0].budget_vnd, '300');

  process.env.FINAI_FINANCE_BOOK_ID = bookId;
  class TestModule {}
  Module({ controllers: [FinanceController], providers: [FinanceService, { provide: PrismaService, useValue: { client: prisma } }] })(TestModule);
  app = await NestFactory.create(TestModule, { logger: false, abortOnError: false });
  await app.listen(0, '127.0.0.1'); base = await app.getUrl();
  let data = await read();
  assert.equal(data.budget, null);
  assert.equal(find(data).status, 'unset');
  assert.equal(find(data).spent, '79');
  await api('PUT', 'budget', {month:'2026-12', amount:'100'}, 'budget');
  assert.equal(find(await read()).status, 'safe');
  await api('POST', 'allocations', {amount:'5000'}, 'allocate');
  const manual = {title:'manual', amount:'1', occurredAt:start, category:'other', jarId};
  await api('POST', 'expenses', manual, 'manual');
  assert.equal(find(await read()).status, 'warning');
  const notice = {...manual, amount:'20'};
  const bank = await api('POST', 'expenses', notice, 'bank:test-source');
  assert.deepEqual(await api('POST', 'expenses', notice, 'bank:test-source'), bank);
  assert.equal(find(await read()).status, 'reached');
  await api('POST', 'expenses', manual, 'manual-next');
  assert.equal(find(await read()).status, 'exceeded');
  await api('POST', 'expenses', {...manual, occurredAt:end}, 'next-month');
  assert.equal((await overview()).expense, '101');

  const plan = await api('POST', 'planned', {
    title:'pending', amount:'70', dueAt:start, direction:'income', jarId,
  }, 'plan');
  assert.equal((await overview()).income,'0');
  assert.equal((await read()).forecast,'9969');
  await sql.query(`
    CREATE FUNCTION reject_confirm() RETURNS trigger LANGUAGE plpgsql AS $$
    BEGIN RAISE EXCEPTION 'injected rollback'; END $$;
    CREATE TRIGGER reject_confirm BEFORE UPDATE OF status ON finance_planned
    FOR EACH ROW WHEN (NEW.status = 'recorded') EXECUTE FUNCTION reject_confirm();
  `);
  await api('POST', 'planned/'+plan.id+'/confirm', {occurredAt:start}, 'confirm-1', 503);
  assert.equal((await read()).planned.length, 1);
  assert.equal((await overview()).income,'0');
  await sql.query('DROP TRIGGER reject_confirm ON finance_planned');
  const receipts = await Promise.all(['confirm-1','confirm-2'].map(key =>
    api('POST', 'planned/'+plan.id+'/confirm', {occurredAt:start}, key)));
  assert.deepEqual(receipts[0], receipts[1]);
  assert.deepEqual(await api('POST', 'planned/'+plan.id+'/confirm', {occurredAt:start}, 'confirm-1'), receipts[0]);
  assert.equal((await read()).forecast,'9969');
  assert.equal((await overview()).income,'70');
  assert.equal((await read()).planned.length,0);
  const cancel = await api('POST','planned', {title:'move',amount:'10',dueAt:start,direction:'expense'},'cancel-plan');
  await api('PUT','planned/'+cancel.id,{title:'edited',amount:'11',dueAt:start,direction:'expense'},'edit');
  assert.equal((await read()).planned[0].amount,'-11');
  await api('DELETE','planned/'+cancel.id,null,'cancel');
  assert.equal((await read()).planned.length,0);

  const destination = await api('POST','jars',{title:'Destination',subtitle:'',styleKey:'target'},'jar');
  await api('PUT','jars/'+jarId+'/settings',{locked:true},'lock');
  data = await read();
  const move = {fromId:jarId,toId:destination.id,amount:'500',expectedRevision:data.revision};
  await api('POST','transfers',move,'locked',409);
  await api('PUT','jars/'+jarId+'/settings',{locked:false},'unlock');
  await api('POST','transfers',move,'stale',409);
  data = await read();
  const totals = await overview();
  const payload = {...move,expectedRevision:data.revision};
  const transfer = await api('POST','transfers',payload,'transfer');
  assert.deepEqual(await api('POST','transfers',payload,'transfer'),transfer);
  const after = await read();
  assert.equal(BigInt(find(after).balance) + 500n, BigInt(find(data).balance));
  assert.equal(find(after,destination.id).balance,'500');
  assert.equal(find(after).spent,find(data).spent);
  assert.equal(after.transfers.length,1);
  const jars = await api('GET','jars');
  assert.equal(jars.history.length,1);
  assert.equal(jars.jars.find(j => j.id === jarId).allocated, '5000');
  assert.equal(jars.jars.find(j => j.id === destination.id).allocated, '0');
  assert.deepEqual(await overview(),totals);
  await api('PUT','jars/'+destination.id+'/settings',{target:'1000',deadline:'2026-12-20T17:00:00Z'},'goal');
  assert.equal(find(await read(),destination.id).goal.remaining,'500');

  const now = new Date('2026-12-03T00:00:00Z');
  assert.equal(goalProgress(100n,now,100n,now,[]).status,'achieved');
  assert.equal(goalProgress(100n,now,10n,now,[]).status,'overdue');
  const soon = new Date('2026-12-08T00:00:00Z');
  assert.equal(goalProgress(100n,soon,10n,now,[]).monthlyNeeded,90n);
  assert.equal(goalProgress(100n,soon,10n,now,[]).status,'insufficient');
  assert.equal(goalProgress(100n,soon,10n,now,[{at:new Date('2026-10-01'),amount:10n}]).status,'risk');
  await api('PUT','budget',{month:'2026-12',amount:'101'},'rounding');
  const ratios = {[jarId]:5000,[destination.id]:5000};
  await api('PUT','jars/ratios',{ratios,expectedRevision:(await read()).revision},'ratios');
  assert.equal((await read()).jars.reduce((sum,j)=>sum+BigInt(j.limit),0n),101n);
  const pendingExpense = await api('POST','planned',{
    title:'planned expense', amount:'25', dueAt:start, direction:'expense', jarId:destination.id,
  }, 'expense-plan');
  const projected = await read();
  const actual = await overview();
  await api('POST','planned/'+pendingExpense.id+'/confirm',{occurredAt:start},'expense-confirm');
  const recorded = await read();
  assert.equal(recorded.forecast, projected.forecast);
  assert.equal(BigInt(find(recorded,destination.id).balance), BigInt(find(projected,destination.id).balance)-25n);
  assert.equal(BigInt((await overview()).expense), BigInt(actual.expense)+25n);
  const beforeRemoval = await overview();
  let active = await read();
  const removeDefault = {
    expectedRevision: active.revision,
    transferRatioToJarId: destination.id,
  };
  const removed = await api('DELETE', 'jars/'+jarId, removeDefault, 'remove-default');
  assert.deepEqual(await api('DELETE', 'jars/'+jarId, removeDefault, 'remove-default'), removed);
  active = await read();
  assert.equal(active.jars[0].limit, '101');
  await api('DELETE','jars/'+destination.id,{expectedRevision:active.revision},'remove-last');
  assert.deepEqual((await read()).jars, []);
  assert.deepEqual(await overview(), beforeRemoval);
  const replacement = await api('POST','jars',{title:'Replacement',subtitle:'',styleKey:'target'},'replacement');
  assert.equal(replacement.bps,10000);
  assert.equal((await read()).jars[0].limit,'101');
  assert.equal((await api('GET','jars')).deletedJars.length,2);
  console.log('TV2 PostgreSQL passed: %d HTTP checks, legacy migration, rollback and goal rules', checks);
} finally {
  if (app) await app.close();
  await prisma.$disconnect();
  await sql.end();
  if (created) await admin.query('DROP DATABASE "' + name + '"');
  await admin.end();
}

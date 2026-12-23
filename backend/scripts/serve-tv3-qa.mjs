// Local QA only. Uses a fresh database and never reads application rows from .env.
import 'reflect-metadata';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readdirSync, readFileSync } from 'node:fs';
import { Test } from '@nestjs/testing';
import pg from 'pg';
import { PrismaPg } from '@prisma/adapter-pg';
import { AppModule } from '../dist/app.module.js';
import { PrismaService } from '../dist/prisma/prisma.service.js';
import { PrismaClient } from '../dist/generated/prisma/client.js';

const port = 3313;
const prefix = 'api';
const config = JSON.parse(readFileSync('.env.native-cluster.json', 'utf8'));
assert.equal(config.port, 5433);
const database = 'finai_tv3_qa_' + randomUUID().replaceAll('-', '');
const pgOptions = {
  host: '127.0.0.1', port: config.port, user: config.adminUser,
  password: config.adminPassword,
};
const admin = new pg.Client({ ...pgOptions, database: 'postgres' });
const sql = new pg.Client({ ...pgOptions, database });
const prisma = new PrismaClient({ adapter: new PrismaPg({ ...pgOptions, database }) });
const bookId = randomUUID();
const taskId = randomUUID();
const attempts = [];
let app;
let created = false;
let stopping = false;

async function stop() {
  if (stopping) return;
  stopping = true;
  try {
    if (app) await app.close();
    await prisma.$disconnect();
    await sql.end();
    if (created) await admin.query('DROP DATABASE "' + database + '"');
  } finally {
    await admin.end();
  }
}
try {
  await admin.connect();
  await admin.query('CREATE DATABASE "' + database + '"');
  created = true;
  await sql.connect();
  for (const path of readdirSync('prisma/migrations', { withFileTypes: true }).filter(p => p.isDirectory()).sort((a,b) => a.name.localeCompare(b.name))) {
    await sql.query(readFileSync('prisma/migrations/' + path.name + '/migration.sql', 'utf8'));
  }
  process.env.FINAI_FINANCE_BOOK_ID = bookId;
  const module = await Test.createTestingModule({ imports: [AppModule] })
    .overrideProvider(PrismaService).useValue(new PrismaService(prisma)).compile();
  app = module.createNestApplication({ logger: false });
  app.setGlobalPrefix(prefix);
  let lostResponse = false;
  app.use((req, res, next) => {
    const key = req.headers['idempotency-key'];
    if (req.method === 'POST' && req.path === '/api/finance/expenses' &&
        typeof key === 'string' && key.startsWith('bank:')) {
      const end = res.end;
      res.end = function (...args) {
        attempts.push({ key, body: req.body, status: res.statusCode });
        if (!lostResponse && res.statusCode === 201) {
          lostResponse = true;
          res.destroy();
          return res;
        }
        return end.apply(res, args);
      };
    }
    next();
  });
  const server = app.getHttpAdapter().getInstance();
  server.get('/__qa/info', (_req, res) => res.json({ taskId, attempts }));
  server.post('/__qa/stop', (_req, res) => {
    res.status(202).end();
    setImmediate(() => void stop().catch(() => { process.exitCode = 1; }));
  });
  await app.listen(port, '127.0.0.1');
  const overview = await fetch('http://127.0.0.1:' + port + '/api/finance/jars');
  assert.equal(overview.status, 200);
  const jars = await overview.json();
  await prisma.financeBook.update({ where: { id: bookId }, data: { openingBalance: 1000000n } });
  const allocation = await fetch('http://127.0.0.1:' + port + '/api/finance/allocations', {
    method: 'POST', headers: { 'content-type': 'application/json', 'idempotency-key': 'tv3-qa-allocation' },
    body: JSON.stringify({ amount: '500000' }),
  });
  assert.equal(allocation.status, 201);
  await prisma.financeTransaction.create({ data: {
    bookId, jarId: jars.jars[0].id, title: 'TV3 fixture chi hôm nay',
    amount: -12500n, category: 'other', occurredAt: new Date(),
  } });
  await prisma.task.create({ data: {
    id: taskId, title: 'TV3 QA • công việc sắp tới',
    startAt: new Date(Date.now() + 3600000), endAt: new Date(Date.now() + 7200000),
  } });
  console.log('TV3 QA ready at http://127.0.0.1:' + port + '/' + prefix);
} catch (error) {
  await stop();
  throw error;
}

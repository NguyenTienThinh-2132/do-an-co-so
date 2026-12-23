import 'reflect-metadata';
import { readFileSync, readdirSync } from 'node:fs';
import { resolve } from 'node:path';
import { parseEnv } from 'node:util';
import { Test } from '@nestjs/testing';
import { PrismaPg } from '@prisma/adapter-pg';
import pg from 'pg';
import { AppModule } from '../dist/app.module.js';
import { FinanceService } from '../dist/finance/finance.service.js';
import { PrismaClient } from '../dist/generated/prisma/client.js';
import { PrismaService } from '../dist/prisma/prisma.service.js';

const database = 'finai_sample_data';
const databaseMarker = 'FinAI persistent sample data';
const bookId = '00000000-0000-4000-8000-000000000003';
const config = JSON.parse(
  readFileSync(new URL('../.env.native-cluster.json', import.meta.url), 'utf8'),
);
const migrations = new URL('../prisma/migrations/', import.meta.url);
process.env.FINAI_FINANCE_BOOK_ID = bookId;
if (process.argv.includes('--gemini')) {
  const settings = parseEnv(
    readFileSync(new URL('../.env', import.meta.url), 'utf8'),
  );
  if (!settings.GEMINI_API_KEY?.trim())
    throw new Error('GEMINI_API_KEY is missing in backend/.env.');
  process.env.GEMINI_API_KEY = settings.GEMINI_API_KEY;
  if (settings.GEMINI_MODEL?.trim())
    process.env.GEMINI_MODEL = settings.GEMINI_MODEL;
}

async function localOptions() {
  for (const port of [config.port, 5432]) {
    if (port !== 5432 && port !== 5433) continue;
    const options = {
      host: '127.0.0.1',
      port,
      user: config.adminUser,
      password: config.adminPassword,
      connectionTimeoutMillis: 1500,
    };
    const admin = new pg.Client({ ...options, database: 'postgres' });
    try {
      await admin.connect();
      const { rows } = await admin.query('SHOW data_directory');
      if (
        resolve(rows[0].data_directory).toLowerCase() !==
        resolve(config.dataDirectory).toLowerCase()
      ) {
        continue;
      }
      await admin.query(
        "SELECT pg_advisory_lock(hashtext('finai_sample_database'))",
      );
      const found = await admin.query(
        "SELECT shobj_description(oid, 'pg_database') AS marker FROM pg_database WHERE datname = $1",
        [database],
      );
      if (!found.rowCount) {
        await admin.query('CREATE DATABASE finai_sample_data');
        await admin.query(
          "COMMENT ON DATABASE finai_sample_data IS 'FinAI persistent sample data'",
        );
      } else if (found.rows[0].marker !== databaseMarker) {
        throw new Error(
          'Existing sample database has no FinAI ownership marker.',
        );
      }
      return { ...options, database };
    } catch (error) {
      if (
        error?.code !== 'ECONNREFUSED' &&
        !/timeout/.test(error?.message ?? '')
      )
        throw error;
    } finally {
      await admin.end().catch(() => {});
    }
  }
  throw new Error(
    'FinAI local PostgreSQL is not running on port 5432 or 5433.',
  );
}

async function migrate(options) {
  const sql = new pg.Client(options);
  await sql.connect();
  try {
    await sql.query('BEGIN');
    await sql.query(
      "SELECT pg_advisory_xact_lock(hashtext('finai_sample_migrations'))",
    );
    await sql.query(
      'CREATE TABLE IF NOT EXISTS finai_sample_migrations (name text PRIMARY KEY)',
    );
    const applied = new Set(
      (await sql.query('SELECT name FROM finai_sample_migrations')).rows.map(
        (r) => r.name,
      ),
    );
    for (const name of readdirSync(migrations, { withFileTypes: true })
      .filter((entry) => entry.isDirectory())
      .map((entry) => entry.name)
      .sort()) {
      if (applied.has(name)) continue;
      await sql.query(
        readFileSync(new URL(`${name}/migration.sql`, migrations), 'utf8'),
      );
      await sql.query(
        'INSERT INTO finai_sample_migrations (name) VALUES ($1)',
        [name],
      );
    }
    await sql.query('COMMIT');
  } catch (error) {
    await sql.query('ROLLBACK');
    throw error;
  } finally {
    await sql.end();
  }
}

async function seed(prisma) {
  return prisma.$transaction(async (tx) => {
    await tx.$queryRaw`SELECT id FROM finance_books WHERE id = ${bookId}::uuid FOR UPDATE`;
    const book = await tx.financeBook.findUniqueOrThrow({
      where: { id: bookId },
    });
    if (book.isDemo) return false;
    if (
      book.openingBalance !== 0n ||
      (await tx.financeTransaction.count({ where: { bookId } })) ||
      (await tx.task.count())
    ) {
      throw new Error(
        'Sample database already has data without its seed marker.',
      );
    }
    const now = Date.now();
    const hour = 3_600_000;
    const offset = 7 * hour;
    const today = Math.floor((now + offset) / (24 * hour)) * 24 * hour - offset;
    const month = new Date(now + offset).toISOString().slice(0, 7);
    const jars = await tx.financeJar.findMany({
      where: { bookId },
      select: { id: true, defaultCode: true, allocationBps: true },
    });
    const essential = jars.find((jar) => jar.defaultCode === 'necessities').id;
    const setAside = 2_000_000n;
    // The amount is divisible by 10,000 so the allocation exactly matches all jar ratios.
    await tx.financeAllocation.create({
      data: {
        bookId,
        amount: setAside,
        createdAt: new Date(today),
        items: {
          create: jars.map((jar) => ({
            jarId: jar.id,
            ratioBps: jar.allocationBps,
            amount: (setAside * BigInt(jar.allocationBps)) / 10_000n,
          })),
        },
      },
    });
    await tx.financeTransaction.createMany({
      data: [
        {
          bookId,
          title: '[Mẫu] Thu nhập tháng',
          amount: 3_000_000n,
          category: 'other',
          occurredAt: new Date(today),
        },
        {
          bookId,
          jarId: essential,
          title: '[Mẫu] Đi chợ',
          amount: -185_000n,
          category: 'food',
          occurredAt: new Date(now - 1_000),
        },
        {
          bookId,
          title: '[Mẫu] Cà phê',
          amount: -45_000n,
          category: 'food',
          occurredAt: new Date(now - 2_000),
        },
      ],
    });
    await tx.financeMonthlyBudget.create({
      data: { bookId, month, amount: 3_000_000n },
    });
    await tx.financePlanned.createMany({
      data: [
        {
          bookId,
          title: '[Mẫu] Tiền internet',
          amount: -250_000n,
          dueAt: new Date(now + 48 * hour),
          category: 'housing',
        },
        {
          bookId,
          title: '[Mẫu] Thu nhập dự kiến',
          amount: 1_500_000n,
          dueAt: new Date(now + 72 * hour),
          category: 'other',
        },
      ],
    });
    await tx.task.createMany({
      data: [
        {
          title: '[Mẫu] Ôn bài thuyết trình FinAI',
          priority: 'high',
          startAt: new Date(now + hour),
          endAt: new Date(now + 2 * hour),
        },
        {
          title: '[Mẫu] Chuẩn bị hóa đơn để thử OCR',
          priority: 'medium',
          startAt: new Date(now + 24 * hour),
          endAt: new Date(now + 25 * hour),
        },
        {
          title: '[Mẫu] Kiểm tra kết nối backend',
          priority: 'low',
          status: 'completed',
          startAt: new Date(now - hour),
          endAt: new Date(now - 1_000),
        },
      ],
    });
    await tx.financeBook.update({
      where: { id: bookId },
      data: {
        isDemo: true,
        revision: { increment: 1 },
        openingBalance: 5_000_000n,
      },
    });
    return true;
  });
}

const options = await localOptions();
await migrate(options);
const prisma = new PrismaClient({ adapter: new PrismaPg(options) });
const module = await Test.createTestingModule({ imports: [AppModule] })
  .overrideProvider(PrismaService)
  .useValue(new PrismaService(prisma))
  .compile();
const app = module.createNestApplication({ logger: false });
app.setGlobalPrefix('api');
try {
  await app.init();
  await app.get(FinanceService).jars();
  const seeded = await seed(prisma);
  const [book, tasks, transactions, planned] = await Promise.all([
    prisma.financeBook.findUniqueOrThrow({ where: { id: bookId } }),
    prisma.task.count(),
    prisma.financeTransaction.count({ where: { bookId } }),
    prisma.financePlanned.count({ where: { bookId } }),
  ]);
  console.log(
    JSON.stringify({
      database,
      seeded,
      demo: book.isDemo,
      tasks,
      transactions,
      planned,
    }),
  );
  if (process.argv.includes('--seed-only')) {
    await app.close();
  } else {
    app.enableShutdownHooks();
    await app.listen(3111, '127.0.0.1');
    console.log('FinAI sample API: http://127.0.0.1:3111/api');
  }
} catch (error) {
  await app.close();
  throw error;
}

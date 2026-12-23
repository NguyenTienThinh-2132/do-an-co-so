import { BadRequestException, ConflictException, NotFoundException } from '@nestjs/common';
import { beforeEach, describe, expect, it } from 'vitest';
import type { PrismaService } from '../prisma/prisma.service.js';
import { FinanceService } from './finance.service.js';

const bookId = '00000000-0000-4000-8000-000000000001';
const jarA = '11111111-1111-4111-8111-111111111111';
const jarB = '22222222-2222-4222-8222-222222222222';

const ids = ['33333333-3333-4333-8333-333333333333', '44444444-4444-4444-8444-444444444444'];

// Sổ trong bộ nhớ, đủ cho snapshot() và write() của khoản chi.
function memoryLedger() {
  const created = new Date('2026-12-01T00:00:00Z');
  const transactions: Record<string, unknown>[] = [];
  const requests = new Map<string, Record<string, unknown>>();
  const book = { id: bookId, openingBalance: 1_000_000n, revision: 0, budget: 0n, isDemo: false };
  const jar = (id: string, bps: number) => ({
    id, bookId, title: id === jarA ? 'Hũ A' : 'Hũ B', subtitle: '', styleKey: 'home',
    allocationBps: bps, locked: false, defaultCode: null, deletedAt: null,
    goalAmount: null, goalDeadline: null, createdAt: created,
  });
  const tx = {
    $queryRaw: async () => [{ id: bookId }],
    financeBook: {
      findUnique: async () => book,
      findUniqueOrThrow: async () => book,
      update: async () => { book.revision++; return book; },
    },
    financeJar: { findMany: async () => [jar(jarA, 10000), jar(jarB, 0)] },
    financeAllocation: {
      findMany: async () => [{
        id: 'a1', bookId, amount: 100_000n, createdAt: created,
        items: [{ jarId: jarA, amount: 100_000n, ratioBps: 10000 }],
      }],
    },
    // Đã chuyển 50.000 đ từ hũ A sang hũ B.
    financeJarTransfer: {
      findMany: async () => [{ id: 't1', bookId, fromId: jarA, toId: jarB, amount: 50_000n, at: created }],
    },
    financeTransaction: {
      findMany: async () => transactions,
      create: async ({ data }: { data: Record<string, unknown> }) => {
        const row = { id: ids[transactions.length] ?? 'thua', plannedId: null, ...data };
        transactions.push(row);
        return row;
      },
      update: async ({ where, data }: { where: { id: string }; data: Record<string, unknown> }) =>
        Object.assign(transactions.find((t) => t.id === where.id)!, data),
      delete: async ({ where }: { where: { id: string } }) =>
        transactions.splice(transactions.findIndex((t) => t.id === where.id), 1)[0],
    },
    financeTransactionSource: { findUnique: async () => null, deleteMany: async () => ({ count: 0 }) },
    financeRequest: {
      findUnique: async ({ where }: { where: { bookId_key: { key: string } } }) =>
        requests.get(where.bookId_key.key) ?? null,
      create: async ({ data }: { data: Record<string, unknown> }) => {
        requests.set(data.key as string, data);
        return data;
      },
    },
  };
  const client = { $transaction: async (fn: (t: typeof tx) => unknown) => fn(tx) };
  return { db: { client } as unknown as PrismaService, transactions };
}

function expense(jarId: string, amount: string) {
  return {
    title: 'Cà phê', amount, category: 'food', occurredAt: '2026-12-20T03:00:00.000Z', jarId,
  };
}

describe('Khoản chi từ hũ tính cả tiền chuyển giữa các hũ', () => {
  let ledger: ReturnType<typeof memoryLedger>;
  let service: FinanceService;
  beforeEach(() => {
    ledger = memoryLedger();
    service = new FinanceService(ledger.db);
  });

  it('cho chi bằng tiền vừa chuyển vào hũ nhận', async () => {
    await expect(service.expense(expense(jarB, '40000'), 'chi-b-40k')).resolves.toMatchObject({ id: ids[0] });
    expect(ledger.transactions).toHaveLength(1);
  });

  it('chặn chi vượt số tiền còn lại sau khi hũ nguồn đã chuyển đi', async () => {
    await expect(service.expense(expense(jarA, '80000'), 'chi-a-80k')).rejects.toBeInstanceOf(BadRequestException);
    expect(ledger.transactions).toHaveLength(0);
  });

  it('khớp số khả dụng mà màn chọn nguồn hiển thị', async () => {
    const sources = (await service.sources()) as { jarId: string | null; availableAmount: string }[];
    expect(sources.find((s) => s.jarId === jarA)?.availableAmount).toBe('50000');
    expect(sources.find((s) => s.jarId === jarB)?.availableAmount).toBe('50000');
    await expect(service.expense(expense(jarA, '50000'), 'chi-a-du')).resolves.toBeDefined();
    await expect(service.expense(expense(jarB, '50001'), 'chi-b-vuot')).rejects.toBeInstanceOf(BadRequestException);
  });
});

describe('Ghi thu, sửa và xóa giao dịch', () => {
  let ledger: ReturnType<typeof memoryLedger>;
  let service: FinanceService;
  const income = (amount: string, jarId: string | null = null) => ({
    title: 'Lương', amount, category: 'other', occurredAt: '2026-12-20T03:00:00.000Z', jarId,
  });
  const available = async (jarId: string | null) => {
    const sources = (await service.sources()) as { jarId: string | null; availableAmount: string }[];
    return sources.find((s) => s.jarId === jarId)?.availableAmount;
  };
  beforeEach(() => {
    ledger = memoryLedger();
    service = new FinanceService(ledger.db);
  });

  it('gửi lại cùng khóa chỉ ghi thu một lần, khác nội dung thì 409', async () => {
    const first = await service.income(income('20000'), 'bank:a');
    await expect(service.income(income('20000'), 'bank:a')).resolves.toEqual(first);
    await expect(service.income(income('1'), 'bank:a')).rejects.toBeInstanceOf(ConflictException);
    expect(ledger.transactions).toHaveLength(1);
    expect(await available(null)).toBe('920000');
  });

  it('không nhận số tiền âm hoặc bằng 0', async () => {
    await expect(service.income(income('-5'), 'k1')).rejects.toBeInstanceOf(BadRequestException);
    await expect(service.income(income('0'), 'k2')).rejects.toBeInstanceOf(BadRequestException);
    expect(ledger.transactions).toHaveLength(0);
  });

  it('sửa khoản chi giữ chiều chi, tính lại nguồn và chặn vượt số tiền', async () => {
    await service.expense(expense(jarB, '40000'), 'chi');
    await service.updateTransaction(ids[0], expense(jarB, '50000'), 'sua');
    expect(ledger.transactions[0]!.amount).toBe(-50_000n);
    expect(await available(jarB)).toBe('0');
    await expect(service.updateTransaction(ids[0], expense(jarB, '50001'), 'sua2'))
      .rejects.toBeInstanceOf(BadRequestException);
  });

  it('xóa trả tiền về hũ, xóa lần nữa báo không còn', async () => {
    await service.expense(expense(jarB, '40000'), 'chi');
    await service.deleteTransaction(ids[0], 'xoa');
    await expect(service.deleteTransaction(ids[0], 'xoa')).resolves.toEqual({ deleted: true });
    expect(await available(jarB)).toBe('50000');
    await expect(service.deleteTransaction(ids[0], 'xoa-2')).rejects.toBeInstanceOf(NotFoundException);
  });

  it('không xóa khoản thu đã được tiêu', async () => {
    await service.income(income('10000', jarB), 'thu');
    await service.expense(expense(jarB, '55000'), 'chi');
    await expect(service.deleteTransaction(ids[0], 'xoa')).rejects.toBeInstanceOf(BadRequestException);
    expect(ledger.transactions).toHaveLength(2);
  });
});

import {
  Injectable,
  Inject,
  BadRequestException,
  ConflictException,
  NotFoundException,
  HttpException,
  ServiceUnavailableException,
} from '@nestjs/common';
import { createHash } from 'node:crypto';
import { PrismaService } from '../prisma/prisma.service.js';
import type { Prisma } from '../generated/prisma/client.js';
import {
  canonical,
  categories,
  date,
  money,
  revision,
  split,
  styles,
  text,
  uuid,
} from './finance.rules.js';
import {
  dayRange,
  matchInput,
  reviewedIds,
  vietnamDay,
} from './expense-reconciliation.rules.js';

import { budgetStatus, goalProgress, monthKey } from './planning.rules.js';

type Tx = Prisma.TransactionClient;
type Body = Record<string, unknown>;
type MatchInput = ReturnType<typeof matchInput>;
const defaults = [
  ['necessities', 'Hũ Thiết yếu', 'Nhà ở, thực phẩm, sinh hoạt', 'home', 5500],
  [
    'long-term',
    'Tiết kiệm dài hạn',
    'Dành dụm cho những mục tiêu lớn',
    'savings',
    1000,
  ],
  [
    'education',
    'Giáo dục & Phát triển',
    'Đầu tư vào kiến thức và kỹ năng',
    'education',
    1000,
  ],
  [
    'enjoyment',
    'Hưởng thụ & Giải trí',
    'Du lịch, cà phê và điều bạn thích',
    'enjoyment',
    1000,
  ],
  [
    'financial-freedom',
    'Đầu tư Tự do tài chính',
    'Chuẩn bị cho tương lai của bạn',
    'investment',
    1000,
  ],
  [
    'giving',
    'Cho đi & Thiện nguyện',
    'Chia sẻ cùng gia đình và cộng đồng',
    'giving',
    500,
  ],
] as const;
function json(value: unknown): Prisma.InputJsonValue {
  return JSON.parse(
    JSON.stringify(value, (_, v: unknown) =>
      typeof v === 'bigint' ? v.toString() : v,
    ),
  ) as Prisma.InputJsonValue;
}

@Injectable()
export class FinanceService {
  readonly bookId = uuid(
    process.env.FINAI_FINANCE_BOOK_ID ?? '00000000-0000-4000-8000-000000000001',
  );
  constructor(@Inject(PrismaService) private readonly db: PrismaService) {}
  private ready?: Promise<void>;
  private async ensureBook() {
    if (!this.ready)
      this.ready = this.initialize().catch((e) => {
        this.ready = undefined;
        throw e;
      });
    return this.ready;
  }
  private async initialize() {
    try {
      await this.db.client.$transaction(async (tx) => {
        const existing = await tx.financeBook.findUnique({
          where: { id: this.bookId },
        });
        if (existing) return;
        await tx.financeBook.create({
          data: {
            id: this.bookId,
            jars: {
              create: defaults.map(
                ([defaultCode, title, subtitle, styleKey, allocationBps]) => ({
                  defaultCode,
                  title,
                  normalizedTitle: title.toLocaleLowerCase('vi'),
                  subtitle,
                  styleKey,
                  allocationBps,
                }),
              ),
            },
          },
        });
      });
    } catch (e) {
      if (!(
        e &&
        typeof e === 'object' &&
        'code' in e &&
        e.code === 'P2002' &&
        (await this.db.client.financeBook.findUnique({
          where: { id: this.bookId },
        }))
      ))
        throw e;
    }
  }
  private async snapshot(tx: Tx) {
    const book = await tx.financeBook.findUniqueOrThrow({
      where: { id: this.bookId },
    });
    const jars = await tx.financeJar.findMany({
      where: { bookId: this.bookId },
      orderBy: [{ createdAt: 'asc' }, { id: 'asc' }],
    });
    const transactions = await tx.financeTransaction.findMany({
      where: { bookId: this.bookId },
      orderBy: [{ occurredAt: 'desc' }, { id: 'asc' }],
    });
    const allocations = await tx.financeAllocation.findMany({
      where: { bookId: this.bookId },
      include: { items: true },
      orderBy: [{ createdAt: 'desc' }, { id: 'asc' }],
    });
    const transfers = await tx.financeJarTransfer.findMany({
      where: { bookId: this.bookId },
      orderBy: [{ at: 'desc' }, { id: 'asc' }],
    });
    const balance = transactions.reduce(
      (s, t) => s + t.amount,
      book.openingBalance,
    );
    const jarDtos = jars.map((j) => ({
      id: j.id,
      title: j.title,
      subtitle: j.subtitle,
      style: j.styleKey,
      bps: j.allocationBps,
      locked: j.locked,
      allocated: allocations
        .flatMap((a) => a.items)
        .filter((i) => i.jarId === j.id)
        .reduce((s, i) => s + i.amount, 0n),
      adjusted: transfers.reduce((sum, t) => sum + (t.toId === j.id ? t.amount : t.fromId === j.id ? -t.amount : 0n), 0n)
        + transactions.filter((t) => t.jarId === j.id && t.amount > 0n)
          .reduce((sum, t) => sum + t.amount, 0n),
      spent: transactions
        .filter((t) => t.jarId === j.id && t.amount < 0n)
        .reduce((s, t) => s - t.amount, 0n),
      default: j.defaultCode !== null,
      deleted: j.deletedAt !== null,
    }));
    const active = jarDtos.filter((j) => !j.deleted);
    const unallocated =
      balance - active.reduce((s, j) => s + j.allocated + j.adjusted - j.spent, 0n);
    const history = allocations.map((a) => ({
      id: a.id,
      amount: a.amount,
      at: a.createdAt,
      amounts: Object.fromEntries(a.items.map((i) => [i.jarId, i.amount])),
      ratios: Object.fromEntries(a.items.map((i) => [i.jarId, i.ratioBps])),
    }));
    return {
      book,
      jars,
      transactions,
      jarDtos,
      active,
      balance,
      unallocated,
      history,
      allocations,
      transfers,
    };
  }
  async jars() {
    return this.read(async (tx) => {
      const s = await this.snapshot(tx);
      return json({
        jars: s.active,
        deletedJars: s.jarDtos.filter((j) => j.deleted),
        history: s.history,
        accountBalance: s.balance,
        revision: s.book.revision,
        isPersistent: true,
      });
    });
  }
  async assistantTotals(start: Date, end: Date) {
    return this.read(async (tx) => {
      const book = await tx.financeBook.findUnique({
        where: { id: this.bookId },
        select: { openingBalance: true },
      });
      if (!book) return null;
      const [ledger, expenses] = await Promise.all([
        tx.financeTransaction.aggregate({
          where: { bookId: this.bookId },
          _sum: { amount: true },
        }),
        tx.financeTransaction.aggregate({
          where: {
            bookId: this.bookId,
            amount: { lt: 0n },
            occurredAt: { gte: start, lt: end },
          },
          _sum: { amount: true },
        }),
      ]);
      return {
        balance: (book.openingBalance + (ledger._sum.amount ?? 0n)).toString(),
        expense: (-(expenses._sum.amount ?? 0n)).toString(),
      };
    }, false);
  }

  async overview(start: unknown, end: unknown, month?: unknown) {
    const from = date(start),
      to = date(end);
    if (from >= to || to.getTime() - from.getTime() > 367 * 86400000)
      throw new BadRequestException('Khoảng ngày không hợp lệ.');
    return this.read(async (tx) => {
      const s = await this.snapshot(tx);
      const entries = s.transactions.filter(
        (t) => t.occurredAt >= from && t.occurredAt < to,
      );
      const attached = await tx.financeTransactionSource.findMany({
        where: {
          bookId: this.bookId,
          transaction: { occurredAt: { gte: from, lt: to } },
        },
        select: { transactionId: true, kind: true, documentDay: true },
      });
      const sourceById = new Map<
        string,
        { kind: string; day: string | null }[]
      >();
      for (const item of attached) {
        const list = sourceById.get(item.transactionId) ?? [];
        list.push({ kind: item.kind, day: item.documentDay });
        sourceById.set(item.transactionId, list);
      }
      return json({
        balance: s.balance,
        initialBalance: s.book.openingBalance,
        budget: month === undefined ? s.book.budget : (await tx.financeMonthlyBudget.findUnique({
          where: { bookId_month: { bookId: this.bookId, month: monthKey(month) } },
        }))?.amount ?? 0n,
        income: entries
          .filter((t) => t.amount > 0n)
          .reduce((v, t) => v + t.amount, 0n),
        expense: entries
          .filter((t) => t.amount < 0n)
          .reduce((v, t) => v - t.amount, 0n),
        transactions: entries.map((t) => ({
          id: t.id,
          title: t.title,
          amount: t.amount,
          occurredAt: t.occurredAt,
          category: t.category,
          jarId: t.jarId,
          note: t.note,
          sources: sourceById.get(t.id) ?? [],
        })),
        upcoming: month === undefined ? [] : await this.pendingInRange(tx, from, to),
        isPersistent: true,
        isDemo: s.book.isDemo,
      });
    });
  }
  private pendingInRange(tx: Tx, from: Date, to: Date) {
    return tx.financePlanned.findMany({
      where: { bookId: this.bookId, status: 'pending', dueAt: { gte: from, lt: to } },
      orderBy: [{ dueAt: 'asc' }, { id: 'asc' }],
    });
  }

  async planning(start: unknown, end: unknown, month: unknown, initialize = true) {
    const from = date(start), to = date(end), key = monthKey(month);
    if (from >= to || to.getTime() - from.getTime() > 32 * 86400000)
      throw new BadRequestException('Khoảng tháng không hợp lệ.');
    return this.read(async (tx) => {
      const s = await this.snapshot(tx);
      const budget = await tx.financeMonthlyBudget.findUnique({
        where: { bookId_month: { bookId: this.bookId, month: key } },
      });
      const planned = await this.pendingInRange(tx, from, to);
      const limits = budget && s.active.length > 0 ? split(budget.amount, s.active.map(j => ({
        id: j.id, allocationBps: j.bps,
      }))) : null;
      const balanceAtEnd = s.transactions.filter(t => t.occurredAt < to)
        .reduce((sum, t) => sum + t.amount, s.book.openingBalance);
      const now = new Date();
      return json({
        budget: budget?.amount ?? null,
        forecast: planned.reduce((sum, p) => sum + p.amount, balanceAtEnd),
        planned,
        revision: s.book.revision,
        transfers: s.transfers.slice(0, 50).map(t => ({
          ...t, fromTitle: s.jars.find(j => j.id === t.fromId)?.title,
          toTitle: s.jars.find(j => j.id === t.toId)?.title,
        })),
        jars: s.active.map(j => {
          const spent = s.transactions.filter(t => t.jarId === j.id && t.amount < 0n
            && t.occurredAt >= from && t.occurredAt < to).reduce((sum, t) => sum - t.amount, 0n);
          const limit = limits?.get(j.id) ?? null;
          const source = s.jars.find(row => row.id === j.id)!;
          const deadline = source.goalDeadline;
          const target = source.goalAmount;
          const balance = j.allocated + j.adjusted - j.spent;
          const history = target === null ? [] : [
            ...s.transactions.filter(t => t.jarId === j.id).map(t => ({ at: t.occurredAt, amount: t.amount })),
            ...s.allocations.flatMap(a => a.items.filter(i => i.jarId === j.id)
              .map(i => ({ at: a.createdAt, amount: i.amount }))),
            ...s.transfers.filter(t => t.fromId === j.id || t.toId === j.id)
              .map(t => ({ at: t.at, amount: t.toId === j.id ? t.amount : -t.amount })),
          ];
          return { id: j.id, title: j.title, locked: j.locked, balance, spent, limit,
            usage: limit ? Number(spent * 10000n / limit) / 100 : null,
            status: budgetStatus(spent, limit),
            goal: target !== null && deadline !== null
              ? goalProgress(target, deadline, balance, now, history) : null };
        }),
      });
    }, initialize);
  }

  setBudget(body: Body, key: unknown) {
    return this.write('monthlyBudget', body, key, async (tx) => {
      const month = monthKey(body.month), amount = money(body.amount);
      await tx.financeMonthlyBudget.upsert({
        where: { bookId_month: { bookId: this.bookId, month } },
        create: { bookId: this.bookId, month, amount }, update: { amount },
      });
      return { saved: true };
    });
  }

  savePlanned(id: unknown, body: Body, key: unknown) {
    const plannedId = id === null ? null : uuid(id);
    return this.write('savePlanned:' + plannedId, body, key, async (tx) => {
      if (body.direction !== 'income' && body.direction !== 'expense')
        throw new BadRequestException('Chiều thu chi không hợp lệ.');
      const jarId = body.jarId == null ? null : uuid(body.jarId);
      if (jarId && !(await tx.financeJar.findFirst({
        where: { id: jarId, bookId: this.bookId, deletedAt: null },
      }))) throw new NotFoundException('Hũ không còn tồn tại.');
      const value = money(body.amount);
      const category = body.category ?? 'other';
      if (typeof category !== 'string' || !categories.includes(category))
        throw new BadRequestException('Danh mục không hợp lệ.');
      const data = {
        title: text(body.title, 80, 'Tên khoản dự kiến'), dueAt: date(body.dueAt),
        amount: body.direction === 'income' ? value : -value, jarId, category,
      };
      if (plannedId) {
        await this.pendingPlan(tx, plannedId);
        await tx.financePlanned.update({ where: { id: plannedId }, data });
        return { id: plannedId };
      }
      const record = await tx.financePlanned.create({ data: { ...data, bookId: this.bookId } });
      return { id: record.id };
    });
  }

  private async pendingPlan(tx: Tx, id: string) {
    const plan = await tx.financePlanned.findFirst({ where: { id, bookId: this.bookId } });
    if (!plan) throw new NotFoundException('Không tìm thấy khoản dự kiến.');
    if (plan.status !== 'pending') throw new ConflictException('Khoản dự kiến đã được xử lý.');
    return plan;
  }

  cancelPlanned(id: unknown, key: unknown) {
    const plannedId = uuid(id);
    return this.write('cancelPlanned:' + plannedId, {}, key, async (tx) => {
      await this.pendingPlan(tx, plannedId);
      await tx.financePlanned.update({ where: { id: plannedId }, data: { status: 'cancelled' } });
      return { cancelled: true };
    });
  }

  confirmPlanned(id: unknown, body: Body, key: unknown) {
    const plannedId = uuid(id);
    return this.write('confirmPlanned:' + plannedId, body, key, async (tx) => {
      const existing = await tx.financeTransaction.findFirst({
        where: { plannedId, bookId: this.bookId },
      });
      if (existing) return { id: existing.id };
      const plan = await this.pendingPlan(tx, plannedId);
      const s = await this.snapshot(tx);
      const jar = s.active.find(j => j.id === plan.jarId);
      if (plan.jarId && !jar) throw new NotFoundException('Hũ không còn tồn tại.');
      if (plan.amount < 0n && -plan.amount > (jar ? jar.allocated + jar.adjusted - jar.spent : s.unallocated))
        throw new BadRequestException('Nguồn tiền không đủ để chi.');
      const entry = await tx.financeTransaction.create({ data: {
        bookId: this.bookId, plannedId, jarId: plan.jarId, title: plan.title,
        amount: plan.amount, category: plan.category, occurredAt: date(body.occurredAt),
      } });
      await tx.financePlanned.update({ where: { id: plannedId }, data: { status: 'recorded' } });
      return { id: entry.id };
    });
  }

  transfer(body: Body, key: unknown) {
    return this.write('jarTransfer', body, key, async (tx) => {
      const amount = money(body.amount), s = await this.snapshot(tx);
      this.checkRevision(body.expectedRevision, s.book.revision);
      const fromId = uuid(body.fromId), toId = uuid(body.toId);
      const from = s.active.find(j => j.id === fromId);
      const to = s.active.find(j => j.id === toId);
      if (!from || !to || from.id === to.id)
        throw new BadRequestException('Chọn hai hũ khác nhau đang hoạt động.');
      if (from.locked) throw new ConflictException('Hũ nguồn đang khóa.');
      if (amount > from.allocated + from.adjusted - from.spent)
        throw new BadRequestException('Số dư hũ nguồn không đủ.');
      return tx.financeJarTransfer.create({ data: {
        bookId: this.bookId, fromId: from.id, toId: to.id, amount,
      } });
    });
  }

  configureJar(id: unknown, body: Body, key: unknown) {
    const jarId = uuid(id);
    return this.write('configureJar:' + jarId, body, key, async (tx) => {
      const jar = await tx.financeJar.findFirst({ where: { id: jarId, bookId: this.bookId, deletedAt: null } });
      if (!jar) throw new NotFoundException('Hũ không còn tồn tại.');
      const locked = body.locked;
      if (locked !== undefined && typeof locked !== 'boolean')
        throw new BadRequestException('Trạng thái khóa không hợp lệ.');
      const data = typeof locked === 'boolean' ? { locked }
        : { goalAmount: money(body.target), goalDeadline: date(body.deadline) };
      await tx.financeJar.update({ where: { id: jarId }, data });
      return { saved: true };
    });
  }

  async sources() {
    return this.read(async (tx) => {
      const s = await this.snapshot(tx);
      return json([
        {
          title: 'Tiền chưa phân bổ',
          availableAmount: s.unallocated,
          jarId: null,
        },
        ...s.active.map((j) => ({
          title: j.title,
          availableAmount: j.allocated + j.adjusted - j.spent,
          jarId: j.id,
        })),
      ]);
    });
  }
  private async read<T>(action: (tx: Tx) => Promise<T>, initialize = true) {
    try {
      if (initialize) await this.ensureBook();
      return await this.db.client.$transaction(action, {
        isolationLevel: 'RepeatableRead',
      });
    } catch (e) {
      if (e instanceof HttpException) throw e;
      throw new ServiceUnavailableException('Chưa đọc được dữ liệu tài chính.');
    }
  }
  private async write(
    operation: string,
    body: Body,
    key: unknown,
    action: (tx: Tx) => Promise<unknown>,
  ) {
    if (!body || typeof body !== 'object' || Array.isArray(body))
      throw new BadRequestException('Dữ liệu không hợp lệ.');
    const requestKey = text(key, 100, 'Mã yêu cầu');
    const hash = createHash('sha256')
      .update(canonical({ operation, body }))
      .digest('hex');
    for (let attempt = 0; attempt < 4; attempt++) {
      try {
        await this.ensureBook();
        return await this.db.client.$transaction(
          async (tx) => {
            await tx.$queryRaw`SELECT id FROM finance_books WHERE id = ${this.bookId}::uuid FOR UPDATE`;
            const old = await tx.financeRequest.findUnique({
              where: { bookId_key: { bookId: this.bookId, key: requestKey } },
            });
            if (old) {
              if (old.hash !== hash || old.operation !== operation)
                throw new ConflictException(
                  'Mã yêu cầu đã dùng cho nội dung khác.',
                );
              return old.response;
            }
            const response = json(await action(tx));
            await tx.financeBook.update({
              where: { id: this.bookId },
              data: { revision: { increment: 1 } },
            });
            await tx.financeRequest.create({
              data: {
                bookId: this.bookId,
                key: requestKey,
                operation,
                hash,
                response,
              },
            });
            return response;
          },
          { isolationLevel: 'Serializable', timeout: 15000 },
        );
      } catch (e) {
        if (e instanceof HttpException) throw e;

        const failure = e as {
          code?: string;
          meta?: { driverAdapterError?: { cause?: { originalCode?: string } } };
        };
        const sqlCode = failure?.meta?.driverAdapterError?.cause?.originalCode;
        if (
          failure?.code === 'P2034' ||
          failure?.code === 'P2002' ||
          (failure?.code === 'P2010' &&
            (sqlCode === '40001' || sqlCode === '40P01'))
        ) {
          if (attempt < 3) continue;
          throw new ConflictException(
            'Dữ liệu vừa thay đổi. Hãy tải lại rồi thử lại.',
          );
        }
        throw new ServiceUnavailableException(
          'Chưa lưu được dữ liệu tài chính. Bạn có thể thử lại cùng mã yêu cầu.',
        );
      }
    }
  }
  private checkRevision(expected: unknown, current: number) {
    if (revision(expected) !== current)
      throw new ConflictException(
        'Dữ liệu đã thay đổi. Đóng form, tải lại rồi thử lại.',
      );
  }
  expense(body: Body, key: unknown) {
    return this.write('expense', body, key, async (tx) => {
      if (typeof key === 'string' && key.trim().startsWith('bank:')) {
        const source = await tx.financeTransactionSource.findUnique({
          where: { bookId_kind_key: {
            bookId: this.bookId, kind: 'bank', key: key.trim().slice(5),
          } },
          include: { transaction: true },
        });
        if (source) {
          if (source.transaction.amount !== -money(body.amount))
            throw new ConflictException('Nguồn này đã được ghi với số tiền khác.');
          return { id: source.transactionId };
        }
      }
      const record = await this.createExpense(tx, body);
      return { id: record.id };
    });
  }

  /** Tiền vào thực tế. Không chọn hũ thì vào phần chưa phân bổ. */
  income(body: Body, key: unknown) {
    return this.write('income', body, key, async (tx) => {
      const entry = this.entryInput(body, 'Tên khoản thu');
      const s = await this.snapshot(tx);
      if (entry.jarId && !s.active.some((j) => j.id === entry.jarId))
        throw new NotFoundException('Hũ không tồn tại hoặc đã xóa.');
      const record = await tx.financeTransaction.create({
        data: { bookId: this.bookId, ...entry },
      });
      return { id: record.id };
    });
  }

  /** Sửa nội dung, số tiền, ngày và nguồn. Không đổi khoản thu thành chi. */
  updateTransaction(id: unknown, body: Body, key: unknown) {
    const recordId = uuid(id);
    return this.write('updateTransaction:' + recordId, body, key, async (tx) => {
      const { record, s } = await this.ownTransaction(tx, recordId);
      const entry = this.entryInput(body, 'Tên giao dịch');
      if (entry.jarId && entry.jarId !== record.jarId &&
          !s.active.some((j) => j.id === entry.jarId))
        throw new NotFoundException('Hũ không tồn tại hoặc đã xóa.');
      const amount = record.amount < 0n ? -entry.amount : entry.amount;
      this.checkSources(s, [
        [record.jarId, -record.amount],
        [entry.jarId, amount],
      ]);
      await tx.financeTransaction.update({
        where: { id: recordId },
        data: { ...entry, amount },
      });
      return { id: recordId };
    });
  }

  /** Xóa hẳn khoản ghi sai và trả tiền về đúng nguồn. */
  deleteTransaction(id: unknown, key: unknown) {
    const recordId = uuid(id);
    return this.write('deleteTransaction:' + recordId, {}, key, async (tx) => {
      const { record, s } = await this.ownTransaction(tx, recordId);
      this.checkSources(s, [[record.jarId, -record.amount]]);
      await tx.financeTransactionSource.deleteMany({
        where: { bookId: this.bookId, transactionId: recordId },
      });
      await tx.financeTransaction.delete({ where: { id: recordId } });
      // Khoản dự kiến quay lại trạng thái chờ để có thể xác nhận lại.
      if (record.plannedId)
        await tx.financePlanned.update({
          where: { id: record.plannedId },
          data: { status: 'pending' },
        });
      return { deleted: true };
    });
  }

  private async ownTransaction(tx: Tx, id: string) {
    const s = await this.snapshot(tx);
    const record = s.transactions.find((t) => t.id === id);
    if (!record) throw new NotFoundException('Giao dịch không còn tồn tại.');
    return { record, s };
  }

  /** Chặn thay đổi làm một nguồn bị rút xuống dưới 0, ví dụ xóa khoản thu đã tiêu. */
  private checkSources(
    s: Awaited<ReturnType<FinanceService['snapshot']>>,
    changes: [string | null, bigint][],
  ) {
    const deltas = new Map<string | null, bigint>();
    for (const [jarId, amount] of changes) {
      // Số dư của hũ đã xóa nằm trong phần chưa phân bổ.
      const source = s.active.some((j) => j.id === jarId) ? jarId : null;
      deltas.set(source, (deltas.get(source) ?? 0n) + amount);
    }
    for (const [source, delta] of deltas) {
      const jar = s.active.find((j) => j.id === source);
      const available = jar
        ? jar.allocated + jar.adjusted - jar.spent
        : s.unallocated;
      if (delta < 0n && available + delta < 0n)
        throw new BadRequestException(
          'Nguồn tiền không đủ cho thay đổi này. Số tiền có thể đã được dùng.',
        );
    }
  }

  private entryInput(body: Body, titleLabel: string) {
    const category = body.category;
    if (typeof category !== 'string' || !categories.includes(category))
      throw new BadRequestException('Danh mục không hợp lệ.');
    return {
      amount: money(body.amount),
      title: text(body.title, 80, titleLabel),
      occurredAt: date(body.occurredAt),
      category,
      note: body.note == null ? null : text(body.note, 500, 'Ghi chú'),
      jarId: body.jarId == null ? null : uuid(body.jarId),
    };
  }

  private async createExpense(tx: Tx, body: Body) {
    const { amount, title, occurredAt, category, note, jarId } =
      this.entryInput(body, 'Tên khoản chi');
    const s = await this.snapshot(tx);
    const jar = jarId ? s.active.find((j) => j.id === jarId) : null;
    if (jarId && !jar)
      throw new NotFoundException('Hũ không tồn tại hoặc đã xóa.');
    // Cùng công thức số khả dụng với sources(), transfer() và confirmPlanned().
    if (amount > (jar ? jar.allocated + jar.adjusted - jar.spent : s.unallocated))
      throw new BadRequestException('Nguồn tiền không đủ để chi.');
    return tx.financeTransaction.create({
      data: {
        bookId: this.bookId,
        jarId,
        title,
        amount: -amount,
        category,
        occurredAt,
        note,
      },
    });
  }

  private async matchedExpenseSources(tx: Tx, input: MatchInput) {
    const links = await tx.financeTransactionSource.findMany({
      where: {
        bookId: this.bookId,
        OR: input.evidence.map(({ kind, key }) => ({ kind, key })),
      },
      include: { transaction: { include: { sources: true } } },
    });
    const records = new Map(links.map((item) => [item.transactionId, item.transaction]));
    for (const item of input.evidence) {
      if (item.kind !== 'bank') continue;
      const request = await tx.financeRequest.findUnique({
        where: { bookId_key: { bookId: this.bookId, key: `bank:${item.key}` } },
      });
      const response = request?.response;
      if (request?.operation !== 'expense' || !response ||
          typeof response !== 'object' || Array.isArray(response) ||
          typeof response.id !== 'string' || records.has(response.id)) continue;
      const record = await tx.financeTransaction.findFirst({
        where: { id: response.id, bookId: this.bookId, amount: { lt: 0n } },
        include: { sources: true },
      });
      if (record) records.set(record.id, record);
    }
    if (records.size > 1) {
      throw new ConflictException(
        'Hai nguồn đã gắn với hai giao dịch khác nhau.',
      );
    }
    return records.values().next().value;
  }

  private async findComparableExpenses(tx: Tx, input: MatchInput) {
    const days = new Set([
      input.day,
      ...input.evidence.flatMap((item) => (item.day ? [item.day] : [])),
    ]);
    const ranges = [...days].map((day) => dayRange(day, input.includeNearby));
    const invoiceHints = input.evidence.flatMap((item) =>
      item.invoiceHint ? [item.invoiceHint] : [],
    );
    return tx.financeTransaction.findMany({
      where: {
        bookId: this.bookId,
        amount: -input.amount,
        OR: [
          ...ranges.flatMap(({ from, to, fromDay, toDay }) => [
            { occurredAt: { gte: from, lt: to } },
            { sources: { some: { documentDay: { gte: fromDay, lt: toDay } } } },
          ]),
          ...(invoiceHints.length
            ? [{ sources: { some: { invoiceHint: { in: invoiceHints } } } }]
            : []),
        ],
      },
      include: { sources: true },
      orderBy: [{ occurredAt: 'desc' }, { id: 'asc' }],
      take: 101,
    });
  }

  async expenseMatches(body: Body) {
    const input = matchInput(body);
    return this.read(async (tx) => {
      const linked = await this.matchedExpenseSources(tx, input);
      const matches = linked
        ? []
        : await this.findComparableExpenses(tx, input);
      if (matches.length > 100) {
        throw new BadRequestException(
          'Quá nhiều khoản tương tự. Thu hẹp khoảng ngày để đối soát.',
        );
      }
      return json({
        linked: linked ? this.expenseMatchDto(linked) : null,
        matches: matches.map((entry) => this.expenseMatchDto(entry)),
      });
    });
  }

  private expenseMatchDto(entry: {
    id: string;
    title: string;
    amount: bigint;
    occurredAt: Date;
    sources: { kind: string }[];
  }) {
    return {
      id: entry.id,
      title: entry.title,
      amount: -entry.amount,
      occurredAt: entry.occurredAt,
      sourceKinds: [...new Set(entry.sources.map((item) => item.kind))],
    };
  }

  reconcileExpense(body: Body, key: unknown) {
    return this.write('reconcileExpense', body, key, async (tx) => {
      const input = matchInput(body);
      const compared = reviewedIds(body.reviewedIds);
      const targetId = body.targetId == null ? null : uuid(body.targetId);
      const linked = await this.matchedExpenseSources(tx, input);
      if (linked && targetId && linked.id !== targetId) {
        throw new ConflictException('Nguồn đã được ghi vào khoản chi khác.');
      }
      if (linked && linked.amount !== -input.amount) {
        throw new ConflictException(
          'Nguồn này đã được ghi với số tiền khác. Hãy xem giao dịch đã lưu.',
        );
      }
      const expense = body.expense;
      if (
        expense == null ||
        typeof expense !== 'object' ||
        Array.isArray(expense)
      ) {
        throw new BadRequestException('Dữ liệu khoản chi không hợp lệ.');
      }
      const draft = expense as Body;
      let record = linked;
      let resolution = 'alreadyRecorded';
      if (!record) {
        const days = [input.day, ...input.evidence.map((item) => item.day)];
        // Check the eventual accounting date for a new transaction as well.
        if (!targetId && !days.includes(vietnamDay(date(draft.occurredAt)))) {
          throw new BadRequestException(
            'Ngày ghi khoản chi cần khớp ngày đã đối soát.',
          );
        }
        const candidates = await this.findComparableExpenses(tx, input);
        if (targetId) {
          const target = candidates.find((entry) => entry.id === targetId);
          if (!target) {
            throw new ConflictException({
              code: 'expense_matches_changed',
              message: 'Khoản chi đã thay đổi. Vui lòng đối soát lại.',
            });
          }
          record = target;
          resolution = 'linked';
        } else {
          if (candidates.some((entry) => !compared.has(entry.id))) {
            throw new ConflictException({
              code: 'expense_matches_changed',
              message: 'Có khoản chi tương tự mới. Vui lòng đối soát lại.',
            });
          }
          const created = await this.createExpense(tx, {
            ...draft,
            amount: input.amount.toString(),
          });
          record = { ...created, sources: [] };
          resolution = 'created';
        }
      }
      const attached = record.sources;
      for (const item of input.evidence) {
        if (attached.some((s) => s.kind === item.kind && s.key === item.key)) {
          continue;
        }
        await tx.financeTransactionSource.create({
          data: {
            bookId: this.bookId,
            transactionId: record.id,
            kind: item.kind,
            key: item.key,
            documentDay: item.day,
            timeKnown: item.timeKnown,
            invoiceHint: item.invoiceHint,
          },
        });
        if (resolution === 'alreadyRecorded') resolution = 'linked';
      }
      return { id: record.id, resolution, occurredAt: record.occurredAt };
    });
  }
  addJar(body: Body, key: unknown) {
    return this.write('addJar', body, key, async (tx) => {
      const title = text(body.title, 50, 'Tên hũ'),
        normalizedTitle = title.toLocaleLowerCase('vi');
      const subtitle =
        body.subtitle === '' ? '' : text(body.subtitle, 120, 'Mô tả');
      if (typeof body.styleKey !== 'string' || !styles.includes(body.styleKey))
        throw new BadRequestException('Kiểu hũ không hợp lệ.');
      if (
        await tx.financeJar.findFirst({
          where: { bookId: this.bookId, normalizedTitle, deletedAt: null },
        })
      )
        throw new ConflictException('Tên hũ đã tồn tại.');
      const activeCount = await tx.financeJar.count({ where: { bookId: this.bookId, deletedAt: null } });
      const j = await tx.financeJar.create({
        data: {
          bookId: this.bookId,
          title,
          normalizedTitle,
          subtitle,
          styleKey: body.styleKey,
          allocationBps: activeCount === 0 ? 10000 : 0,
        },
      });
      return {
        id: j.id,
        title: j.title,
        subtitle: j.subtitle,
        style: j.styleKey,
        bps: j.allocationBps,
        allocated: 0n,
        spent: 0n,
        default: false,
        deleted: false,
      };
    });
  }
  ratios(body: Body, key: unknown) {
    return this.write('ratios', body, key, async (tx) => {
      const s = await this.snapshot(tx);
      this.checkRevision(body.expectedRevision, s.book.revision);
      if (
        !body.ratios ||
        typeof body.ratios !== 'object' ||
        Array.isArray(body.ratios)
      )
        throw new BadRequestException('Tỷ lệ không hợp lệ.');
      const ratios = body.ratios as Record<string, unknown>;
      if (
        Object.keys(ratios).length !== s.active.length ||
        s.active.some(
          (j) =>
            !Number.isInteger(ratios[j.id]) ||
            (ratios[j.id] as number) < 0 ||
            (ratios[j.id] as number) > 10000,
        ) ||
        Object.values(ratios).reduce<number>(
          (v, n) => v + (typeof n === 'number' ? n : NaN),
          0,
        ) !== 10000
      )
        throw new BadRequestException(
          'Cần tỷ lệ của tất cả hũ, tổng đúng 100%.',
        );
      for (const j of s.active)
        await tx.financeJar.update({
          where: { id: j.id },
          data: { allocationBps: ratios[j.id] as number },
        });
      return { saved: true };
    });
  }
  allocate(body: Body, key: unknown) {
    return this.write('allocate', body, key, async (tx) => {
      const amount = money(body.amount),
        s = await this.snapshot(tx);
      if (body.expectedRevision != null)
        this.checkRevision(body.expectedRevision, s.book.revision);
      if (amount > s.unallocated)
        throw new BadRequestException('Tiền chưa phân bổ không đủ.');
      const parts = split(
        amount,
        s.jars.filter((j) => !j.deletedAt),
      );
      const record = await tx.financeAllocation.create({
        data: {
          bookId: this.bookId,
          amount,
          items: {
            create: s.active.map((j) => ({
              jarId: j.id,
              amount: parts.get(j.id)!,
              ratioBps: j.bps,
            })),
          },
        },
        include: { items: true },
      });
      return {
        id: record.id,
        amount: record.amount,
        at: record.createdAt,
        amounts: Object.fromEntries(
          record.items.map((i) => [i.jarId, i.amount]),
        ),
        ratios: Object.fromEntries(
          record.items.map((i) => [i.jarId, i.ratioBps]),
        ),
      };
    });
  }
  deleteJar(id: unknown, body: Body, key: unknown) {
    const jarId = uuid(id);
    return this.write('deleteJar:' + jarId, body, key, async (tx) => {
      const s = await this.snapshot(tx);
      this.checkRevision(body.expectedRevision, s.book.revision);
      const j = s.active.find((j) => j.id === jarId);
      if (!j) throw new NotFoundException('Hũ không tồn tại hoặc đã xóa.');
      if (j.bps > 0 && s.active.length > 1) {
        const other = s.active.find(
          (x) => x.id === body.transferRatioToJarId && x.id !== jarId,
        );
        if (!other)
          throw new BadRequestException('Chọn hũ nhận tỷ lệ trước khi xóa.');
        await tx.financeJar.update({
          where: { id: other.id },
          data: { allocationBps: other.bps + j.bps },
        });
      }
      await tx.financeJar.update({
        where: { id: jarId },
        data: { deletedAt: new Date(), allocationBps: 0 },
      });
      return { deleted: true };
    });
  }
}

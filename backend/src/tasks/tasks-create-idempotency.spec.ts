import {
  BadRequestException,
  ConflictException,
  ServiceUnavailableException,
} from '@nestjs/common';
import { Prisma } from '../generated/prisma/client.js';
import type { PrismaService } from '../prisma/prisma.service.js';
import { CreateTaskDto } from './dto/create-task.dto.js';
import { TasksService } from './tasks.service.js';

describe('TasksService.create với Idempotency-Key', () => {
  const key = '6f1d2c3b-4a5e-4f60-8a7b-9c0d1e2f3a4b';
  const dto = Object.assign(new CreateTaskDto(), {
    title: 'Nộp báo cáo',
    startAt: '2026-12-23T09:00:00+07:00',
    endAt: '2026-12-23T10:00:00+07:00',
  });
  const saved = {
    id: key,
    title: 'Nộp báo cáo',
    description: null,
    categoryId: null,
    startAt: new Date('2026-12-23T02:00:00Z'),
    endAt: new Date('2026-12-23T03:00:00Z'),
    priority: 'medium',
    status: 'pending',
    version: 1,
  };

  function setup() {
    const rows = new Map<string, typeof saved>();
    const task = {
      findUnique: vi.fn(async ({ where }: { where: { id: string } }) => rows.get(where.id) ?? null),
      create: vi.fn(async ({ data }: { data: typeof saved }) => {
        if (rows.has(data.id)) {
          throw new Prisma.PrismaClientKnownRequestError('dup', { code: 'P2002', clientVersion: 'test' });
        }
        const row = { ...data, version: 1 };
        rows.set(data.id, row);
        return row;
      }),
    };
    const taskTombstone = { findUnique: vi.fn().mockResolvedValue(null) };
    const service = new TasksService({ client: { task, taskTombstone } } as unknown as PrismaService);
    return { service, task, taskTombstone, rows };
  }

  it('dùng khóa làm ID và gửi lại cùng nội dung chỉ có một công việc', async () => {
    const { service, task, rows } = setup();
    const first = await service.create(dto, key);
    const replay = await service.create(dto, key.toUpperCase());
    expect(first.id).toBe(key);
    expect(replay).toEqual(first);
    expect(task.create).toHaveBeenCalledTimes(1);
    expect(rows.size).toBe(1);
  });

  it('hai lần gửi đồng thời vẫn trả cùng một bản ghi', async () => {
    const { service, task, rows } = setup();
    // Lần đọc đầu của cả hai đều chưa thấy bản ghi.
    task.findUnique.mockResolvedValueOnce(null).mockResolvedValueOnce(null);
    const [a, b] = await Promise.all([service.create(dto, key), service.create(dto, key)]);
    expect(a.id).toBe(key);
    expect(b.id).toBe(key);
    expect(rows.size).toBe(1);
  });

  it('cùng khóa khác nội dung trả 409 và không ghi', async () => {
    const { service, task } = setup();
    await service.create(dto, key);
    await expect(
      service.create(Object.assign(new CreateTaskDto(), dto, { title: 'Tên khác' }), key),
    ).rejects.toBeInstanceOf(ConflictException);
    expect(task.create).toHaveBeenCalledTimes(1);
  });

  it('không hồi sinh công việc đã xóa', async () => {
    const { service, task, taskTombstone } = setup();
    taskTombstone.findUnique.mockResolvedValue({ taskId: key, version: 2 });
    await expect(service.create(dto, key)).rejects.toBeInstanceOf(ConflictException);
    expect(task.create).not.toHaveBeenCalled();
  });

  it('từ chối khóa không phải UUID', async () => {
    const { service, task } = setup();
    await expect(service.create(dto, 'abc')).rejects.toBeInstanceOf(BadRequestException);
    expect(task.create).not.toHaveBeenCalled();
  });

  it('lỗi database vẫn là 503 không lộ chi tiết', async () => {
    const { service, task } = setup();
    task.create.mockRejectedValue(new Error('private database details'));
    const failure = await service.create(dto, key).catch((e: unknown) => e);
    expect(failure).toBeInstanceOf(ServiceUnavailableException);
    expect(JSON.stringify((failure as ServiceUnavailableException).getResponse())).not.toContain('private');
  });
});

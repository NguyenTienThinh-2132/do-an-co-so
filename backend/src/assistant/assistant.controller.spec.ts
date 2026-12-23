import { Test } from '@nestjs/testing';
import type { INestApplication } from '@nestjs/common';
import request from 'supertest';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { FinanceService } from '../finance/finance.service.js';
import { TasksService } from '../tasks/tasks.service.js';
import { AssistantController } from './assistant.controller.js';
import { AssistantService } from './assistant.service.js';

const query = {
  start: '2026-12-01T17:00:00.000Z',
  end: '2026-12-02T17:00:00.000Z',
};

function completion(output: unknown[]) {
  return Response.json({ status: 'completed', output });
}

describe('Assistant HTTP', () => {
  let app: INestApplication;
  const assistantTotals = vi.fn();
  const list = vi.fn();

  beforeEach(async () => {
    vi.stubEnv('OPENAI_API_KEY', '');
    vi.stubEnv('GEMINI_API_KEY', '');
    assistantTotals.mockReset();
    list.mockReset();
    const module = await Test.createTestingModule({
      controllers: [AssistantController],
      providers: [
        AssistantService,
        { provide: FinanceService, useValue: { assistantTotals } },
        { provide: TasksService, useValue: { list } },
      ],
    }).compile();
    app = module.createNestApplication();
    await app.init();
  });

  afterEach(async () => {
    await app.close();
    vi.unstubAllGlobals();
    vi.unstubAllEnvs();
  });

  it('reports simulation when the key is absent and validates dates before any upstream call', async () => {
    const fetch = vi.fn();
    vi.stubGlobal('fetch', fetch);
    await request(app.getHttpServer())
      .get('/assistant/status')
      .expect(200, { enabled: false });
    await request(app.getHttpServer())
      .post('/assistant/reply')
      .send({ text: 'Hôm nay chi bao nhiêu?', query })
      .expect(503);
    vi.stubEnv('OPENAI_API_KEY', 'mock-key');
    await request(app.getHttpServer())
      .get('/assistant/status')
      .expect(200, { enabled: true, provider: 'openai' });
    await request(app.getHttpServer())
      .post('/assistant/reply')
      .send({ text: 'Chi bao nhiêu?', query: { ...query, end: query.start } })
      .expect(400);
    expect(fetch).not.toHaveBeenCalled();
  });

  it('prefers Gemini and replays tool metadata with the read-only result', async () => {
    vi.stubEnv('OPENAI_API_KEY', 'mock-openai-key');
    vi.stubEnv('GEMINI_API_KEY', 'mock-gemini-key');
    assistantTotals.mockResolvedValue({ balance: '912500', expense: '87500' });
    const message = {
      role: 'assistant',
      content: null,
      tool_calls: [
        {
          id: 'gemini-fixture-call',
          type: 'function',
          function: { name: 'read_finance', arguments: '{"metric":"balance"}' },
          extra_content: { google: { thought_signature: 'fixture-metadata' } },
        },
      ],
    };
    const fetch = vi
      .fn()
      .mockResolvedValueOnce(
        Response.json({ choices: [{ message, finish_reason: 'tool_calls' }] }),
      )
      .mockResolvedValueOnce(
        Response.json({
          choices: [
            {
              finish_reason: 'stop',
              message: {
                role: 'assistant',
                content: 'Số dư hiện tại là 912.500 ₫.',
              },
            },
          ],
        }),
      );
    vi.stubGlobal('fetch', fetch);
    await request(app.getHttpServer())
      .get('/assistant/status')
      .expect(200, { enabled: true, provider: 'gemini' });
    await request(app.getHttpServer())
      .post('/assistant/reply')
      .send({ text: 'Còn bao nhiêu tiền?', query })
      .expect(200, { text: 'Số dư hiện tại là 912.500 ₫.' });
    expect(fetch).toHaveBeenCalledTimes(2);
    expect(fetch.mock.calls[0][0]).toBe(
      'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions',
    );
    expect(fetch.mock.calls[0][1].headers.Authorization).toBe(
      'Bearer mock-gemini-key',
    );
    expect(JSON.parse(fetch.mock.calls[1][1].body).messages.slice(-2)).toEqual([
      message,
      {
        role: 'tool',
        tool_call_id: 'gemini-fixture-call',
        content: '{"balanceVnd":"912500"}',
      },
    ]);
  });

  it('uses real-read ports for tool outputs and excludes unneeded ledger and task fields', async () => {
    vi.stubEnv('OPENAI_API_KEY', 'mock-key');
    assistantTotals.mockResolvedValue({ balance: '912500', expense: '87500' });
    list.mockResolvedValue([
      {
        id: 'fixture-id',
        title: 'Bài tập',
        description: 'Không gửi mô tả',
        startAt: new Date(query.start),
        endAt: new Date(query.end),
        status: 'pending',
        priority: 'high',
      },
    ]);
    const call = (id: string, name: string, args: object) =>
      completion([
        {
          type: 'function_call',
          call_id: id,
          name,
          arguments: JSON.stringify(args),
        },
      ]);
    const fetch = vi
      .fn()
      .mockResolvedValueOnce(
        call('f1', 'read_finance', { metric: 'selected_expense' }),
      )
      .mockResolvedValueOnce(
        call('f2', 'read_tasks', {
          period: 'selected',
          high_priority_only: false,
        }),
      )
      .mockResolvedValueOnce(
        completion([
          {
            type: 'message',
            role: 'assistant',
            content: [
              {
                type: 'output_text',
                text: 'Đã chi 87.500 ₫ và có việc Bài tập.',
              },
            ],
          },
        ]),
      );
    vi.stubGlobal('fetch', fetch);
    await request(app.getHttpServer())
      .post('/assistant/reply')
      .send({ text: 'Chi và việc trong khoảng này?', query })
      .expect(200, { text: 'Đã chi 87.500 ₫ và có việc Bài tập.' });
    expect(assistantTotals).toHaveBeenCalledWith(
      new Date(query.start),
      new Date(query.end),
    );
    expect(list).toHaveBeenCalledWith(expect.objectContaining(query));
    const first = fetch.mock.calls[0];
    expect(first[0]).toBe('https://api.openai.com/v1/responses');
    expect(JSON.parse(first[1].body)).toMatchObject({
      store: false,
      max_output_tokens: 650,
    });
    const sent = JSON.parse(fetch.mock.calls[2][1].body);
    const results = sent.input.filter(
      (part: { type?: string }) => part.type === 'function_call_output',
    );
    expect(JSON.parse(results[0].output)).toEqual({
      expenseVnd: '87500',
      ...query,
    });
    expect(JSON.parse(results[1].output).tasks).toEqual([
      {
        title: 'Bài tập',
        startAt: query.start,
        endAt: query.end,
        status: 'pending',
        priority: 'high',
      },
    ]);
  });

  it('sanitizes provider errors and stops after one failed upstream call', async () => {
    vi.stubEnv('OPENAI_API_KEY', 'mock-key');
    const fetch = vi
      .fn()
      .mockResolvedValue(
        Response.json({ message: 'private error' }, { status: 429 }),
      );
    vi.stubGlobal('fetch', fetch);
    const response = await request(app.getHttpServer())
      .post('/assistant/reply')
      .send({ text: 'Số dư?', query })
      .expect(503);
    expect(response.text).not.toContain('private error');
    expect(fetch).toHaveBeenCalledTimes(1);
  });
});

import { BadRequestException } from '@nestjs/common';
import { money, uuid } from './finance.rules.js';

export type Evidence = {
  kind: 'receipt' | 'bank';
  key: string;
  day: string | null;
  timeKnown: boolean;
  invoiceHint: string | null;
};

export function calendarDay(value: unknown): string {
  if (typeof value === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(value)) {
    const day = new Date(value + 'T00:00:00Z');
    if (Number.isFinite(day.getTime()) && day.toISOString().startsWith(value)) {
      return value;
    }
  }
  throw new BadRequestException('Ngày đối soát không hợp lệ.');
}

export function vietnamDay(time: Date): string {
  return new Date(time.getTime() + 7 * 3600000).toISOString().slice(0, 10);
}

export function dayRange(day: string, includeNearby: boolean) {
  const center = Date.parse(day + 'T00:00:00+07:00');
  const width = includeNearby ? 3 : 0;
  const days = 86400000;
  const from = new Date(center - width * days);
  const to = new Date(center + (width + 1) * days);
  return {
    from,
    to,
    fromDay: vietnamDay(from),
    toDay: vietnamDay(to),
  };
}

function source(raw: unknown): Evidence {
  if (raw === null || typeof raw !== 'object' || Array.isArray(raw)) {
    throw new BadRequestException('Nguồn giao dịch không hợp lệ.');
  }
  const item = raw as Record<string, unknown>;
  const { kind, key } = item;
  if (
    typeof key !== 'string' ||
    !(
      (kind === 'receipt' && /^[a-f0-9]{64}$/.test(key)) ||
      (kind === 'bank' && /^[a-zA-Z0-9._:-]{1,150}$/.test(key))
    )
  ) {
    throw new BadRequestException('Mã nguồn giao dịch không hợp lệ.');
  }
  if (kind !== 'receipt' && kind !== 'bank') {
    throw new BadRequestException('Loại nguồn giao dịch không hợp lệ.');
  }
  const hint = item.invoiceHint;
  if (
    hint != null &&
    (kind !== 'receipt' ||
      typeof hint !== 'string' ||
      !/^[a-f0-9]{64}$/.test(hint))
  ) {
    throw new BadRequestException('Mã gợi ý hóa đơn không hợp lệ.');
  }
  return {
    kind,
    key,
    day: item.day == null ? null : calendarDay(item.day),
    timeKnown: item.day != null && item.timeKnown === true,
    invoiceHint: typeof hint === 'string' ? hint : null,
  };
}

export function matchInput(body: Record<string, unknown>) {
  if (
    !body ||
    !Array.isArray(body.evidence) ||
    body.evidence.length < 1 ||
    body.evidence.length > 2
  ) {
    throw new BadRequestException('Cần một hóa đơn hoặc thông báo trừ tiền.');
  }
  const evidence = body.evidence.map(source);
  if (new Set(evidence.map((item) => item.kind)).size !== evidence.length) {
    throw new BadRequestException('Chọn tối đa một nguồn mỗi loại.');
  }
  return {
    amount: money(body.amount),
    day: calendarDay(body.day),
    evidence,
    includeNearby: body.includeNearby === true,
  };
}

export function reviewedIds(value: unknown): Set<string> {
  if (!Array.isArray(value) || value.length > 100) {
    throw new BadRequestException('Danh sách đã đối soát không hợp lệ.');
  }
  return new Set(value.map(uuid));
}

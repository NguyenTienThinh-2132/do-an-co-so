import { BadRequestException } from '@nestjs/common';

export const dayMs = 86400000;
export function monthKey(value: unknown): string {
  if (typeof value !== 'string' || !/^\d{4}-(0[1-9]|1[0-2])$/.test(value))
    throw new BadRequestException('Tháng ngân sách không hợp lệ.');
  return value;
}

export function budgetStatus(spent: bigint, limit: bigint | null) {
  if (limit === null) return 'unset';
  if (spent > limit) return 'exceeded';
  if (limit === 0n) return 'safe';
  if (spent === limit) return 'reached';
  return spent * 5n >= limit * 4n ? 'warning' : 'safe';
}

export function goalProgress(
  target: bigint, deadline: Date, balance: bigint, now: Date,
  history: { at: Date; amount: bigint }[],
) {
  const remaining = balance >= target ? 0n : target - balance;
  const days = Math.max(0, (deadline.getTime() - now.getTime()) / dayMs);
  const months = BigInt(Math.max(1, Math.ceil(days / 30)));
  const monthlyNeeded = (remaining + months - 1n) / months;
  const cutoff = new Date(now.getTime() - 30 * dayMs);
  const hasHistory = history.some((entry) => entry.at <= cutoff);
  const monthlyNet = history.filter((e) => e.at > cutoff && e.at <= now)
    .reduce((total, entry) => total + entry.amount, 0n);
  const status = remaining === 0n ? 'achieved' : days === 0 ? 'overdue'
    : !hasHistory ? 'insufficient'
    : monthlyNet * BigInt(Math.floor(days * 1000)) < remaining * 30000n
      ? 'risk' : 'onTrack';
  return { target, deadline, remaining, monthlyNeeded, status,
    progress: Number(balance * 1000n / target) / 10 };
}

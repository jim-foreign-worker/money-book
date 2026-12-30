// stats-export 의 확인 부분. 네트워크·DB 없이 시험한다(supabase/tests/stats_export_test.ts).
import { same } from '../revenuecat-webhook/logic.ts';

export const MIN_KEY = 32;
export const MAX_DAYS = 180;

/// 열쇠가 없거나 짧으면 꺼진 것(503), 틀리면 401, 맞으면 null.
export function refuse(authorization: string | null, key: string | undefined): number | null {
  if (!key || key.length < MIN_KEY) return 503;
  return same(authorization ?? '', `Bearer ${key}`) ? null : 401;
}

const time = (day: unknown): number | null => {
  if (typeof day !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(day)) return null;
  const t = Date.parse(day + 'T00:00:00Z');
  return Number.isNaN(t) || new Date(t).toISOString().slice(0, 10) !== day ? null : t;
};

/// 양 끝을 포함해 최대 180일. 틀리면 null.
export function range(body: unknown): { from: string; to: string } | null {
  const { from, to } = (body ?? {}) as Record<string, unknown>;
  const a = time(from), b = time(to);
  if (a === null || b === null || b < a || (b - a) / 86400_000 + 1 > MAX_DAYS) return null;
  return { from: from as string, to: to as string };
}

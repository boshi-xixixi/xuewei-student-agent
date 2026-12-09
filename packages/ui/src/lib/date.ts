/**
 * 日期时间格式化。
 *
 * 不直接用 Intl 的 format() 输出：zh-CN 在不同 ICU 版本下分隔符不一致
 * （实测会输出 2026/12/04 而不是 2026-12-04），所以用 formatToParts 取各部分再自行拼接。
 * 时区统一钉在 Asia/Shanghai，避免结果随运行机器时区漂移。
 */

/** 统一时区：用户在中国，后端时间戳带时区 */
const TIME_ZONE = "Asia/Shanghai";

/** 取指定时间戳在 Asia/Shanghai 下的各部分；非法时间返回 null */
function parts(iso: string, withTime: boolean, withSeconds = false): Record<string, string> | null {
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return null;

  const formatter = new Intl.DateTimeFormat("en-CA", {
    timeZone: TIME_ZONE,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    ...(withTime
      ? {
          hour: "2-digit",
          minute: "2-digit",
          ...(withSeconds ? { second: "2-digit" } : {}),
          // h23 保证午夜是 00 而不是 24
          hourCycle: "h23",
        }
      : {}),
  });

  const result: Record<string, string> = {};
  for (const part of formatter.formatToParts(date)) {
    result[part.type] = part.value;
  }
  return result;
}

/** 空值与非法值的统一占位符 */
const EMPTY = "—";

/**
 * 格式化成 YYYY-MM-DD。
 */
export function formatDate(iso: string | null | undefined): string {
  if (!iso) return EMPTY;
  const p = parts(iso, false);
  if (!p) return EMPTY;
  return `${p.year}-${p.month}-${p.day}`;
}

/**
 * 格式化成 MM-DD HH:mm。
 */
export function formatDateTime(iso: string | null | undefined): string {
  if (!iso) return EMPTY;
  const p = parts(iso, true);
  if (!p) return EMPTY;
  return `${p.month}-${p.day} ${p.hour}:${p.minute}`;
}

/**
 * 格式化成 HH:mm。
 */
export function formatTime(iso: string | null | undefined): string {
  if (!iso) return EMPTY;
  const p = parts(iso, true);
  if (!p) return EMPTY;
  return `${p.hour}:${p.minute}`;
}

/**
 * 格式化成 HH:mm:ss，事件浏览用。
 */
export function formatTimeWithSeconds(iso: string | null | undefined): string {
  if (!iso) return EMPTY;
  const p = parts(iso, true, true);
  if (!p) return EMPTY;
  return `${p.hour}:${p.minute}:${p.second}`;
}

/**
 * 取当前时刻在 Asia/Shanghai 下的 YYYY-MM-DD。
 */
export function todayDate(): string {
  return formatDate(new Date().toISOString());
}

/**
 * 取 N 天前在 Asia/Shanghai 下的 YYYY-MM-DD。
 */
export function daysAgoDate(days: number): string {
  return formatDate(new Date(Date.now() - days * 86400 * 1000).toISOString());
}

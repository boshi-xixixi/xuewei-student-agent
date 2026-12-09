/** 考试与成绩表单共用的本地化与校验函数。 */

/** 解析表单默认课程：编辑记录和有效筛选优先，空字符串视为未选择。 */
export function resolveDefaultCourseId(
  currentCourseId: string | null | undefined,
  defaultCourseId: string | null | undefined,
  courses: ReadonlyArray<{ id: string }>,
): string {
  return currentCourseId || defaultCourseId || courses[0]?.id || "";
}

/** 成绩类型到中文标签的映射，未知类型保留原值，避免吞掉后续新增枚举。 */
export const GRADE_TYPE_LABELS: Record<string, string> = {
  final: "期末",
  midterm: "期中",
  retake: "重修",
  makeup: "补考",
  quiz: "测验",
  other: "其他",
};

/** 考试状态到中文标签的映射。 */
export const EXAM_STATUS_LABELS: Record<string, string> = {
  scheduled: "待考试",
  completed: "已结束",
  cancelled: "已取消",
};

/** 将带时区 ISO 时间转为 datetime-local 可显示的中国时间。 */
export function toChinaDateTimeLocal(value: string | null | undefined): string {
  if (!value) return "";
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return "";
  const china = new Date(date.getTime() + 8 * 60 * 60 * 1000);
  return china.toISOString().slice(0, 16);
}

/** 把用户输入的中国本地时间转换为带时区 ISO，避免浏览器所在时区影响结果。 */
export function fromChinaDateTimeLocal(value: string): string | null {
  if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(value)) return null;
  const date = new Date(`${value}:00+08:00`);
  if (Number.isNaN(date.getTime())) return null;
  // JS 会把 2 月 31 日等非法日期自动进位；反格式化比对可拒绝这种输入。
  const normalized = new Date(date.getTime() + 8 * 60 * 60 * 1000).toISOString().slice(0, 16);
  return normalized === value ? date.toISOString() : null;
}

/** 格式化考试日期与时间；无效时间返回“时间待定”，不展示 Invalid Date。 */
export function formatExamTime(startAt: string, endAt?: string | null): string {
  const start = new Date(startAt);
  if (Number.isNaN(start.getTime())) return "时间待定";
  const date = new Intl.DateTimeFormat("zh-CN", {
    timeZone: "Asia/Shanghai",
    month: "long",
    day: "numeric",
    weekday: "short",
  }).format(start);
  const time = new Intl.DateTimeFormat("zh-CN", {
    timeZone: "Asia/Shanghai",
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
  }).format(start);
  if (!endAt) return `${date} · ${time}`;
  const end = new Date(endAt);
  if (Number.isNaN(end.getTime())) return `${date} · ${time}`;
  const endTime = new Intl.DateTimeFormat("zh-CN", {
    timeZone: "Asia/Shanghai",
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
  }).format(end);
  return `${date} · ${time}–${endTime}`;
}

/** 取中国时区的日历日序号，避免“明早考试”被 24 小时向上取整算成后天。 */
function chinaCalendarDay(date: Date): number {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Shanghai",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).formatToParts(date);
  const values = Object.fromEntries(parts.map((part) => [part.type, part.value]));
  return Date.UTC(Number(values.year), Number(values.month) - 1, Number(values.day)) / 86_400_000;
}

/** 计算考试距离现在的中国日历日描述；已开始或无效时间返回空字符串。 */
export function examCountdown(startAt: string, now = new Date()): string {
  const start = new Date(startAt);
  if (Number.isNaN(start.getTime()) || start.getTime() <= now.getTime()) return "";
  const days = chinaCalendarDay(start) - chinaCalendarDay(now);
  if (days <= 0) return "今天";
  if (days === 1) return "明天";
  return `还有 ${days} 天`;
}

/** 校验百分制成绩和学分，返回中文错误；通过时返回 null。 */
export function validateGrade(score: string, credits: string): string | null {
  if (!score.trim()) return "请填写 0–100 之间的成绩";
  if (!credits.trim()) return "请填写 0–30 之间的学分";
  const numericScore = Number(score);
  const numericCredits = Number(credits);
  if (!Number.isFinite(numericScore) || numericScore < 0 || numericScore > 100) {
    return "成绩需为 0–100 之间的数字";
  }
  if (!Number.isFinite(numericCredits) || numericCredits < 0 || numericCredits > 30) {
    return "学分需为 0–30 之间的数字";
  }
  return null;
}

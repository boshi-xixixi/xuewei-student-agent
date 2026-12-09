import { cn } from "../lib/cn";

export interface ProgressProps {
  /** 0~1 的进度值 */
  value: number;
  /** 进度条左侧标签 */
  label?: string;
  /** 进度条右侧说明文字 */
  hint?: string;
  /** 超过该比例转为红笔告警色，默认 1（用尽才变红） */
  warnAt?: number;
  className?: string;
}

/**
 * 进度条。高 5px、圆角 3px，填充用 scaleX 生长，不改 width。
 */
export function Progress({ value, label, hint, warnAt = 1, className }: ProgressProps) {
  const clamped = Math.min(Math.max(value, 0), 1);
  const isWarn = clamped >= warnAt;

  return (
    <div className={cn("flex items-center gap-3", className)}>
      <div
        className="h-[5px] w-[110px] shrink-0 overflow-hidden rounded-[3px] bg-line-strong"
        role="progressbar"
        aria-valuenow={Math.round(clamped * 100)}
        aria-valuemin={0}
        aria-valuemax={100}
        aria-label={label ?? "进度"}
      >
        <div
          className={cn(
            "h-full w-full origin-left rounded-[3px] transition-transform duration-(--dur-slow) ease-(--ease-out)",
            isWarn ? "bg-redpen" : "bg-pen",
          )}
          style={{ transform: `scaleX(${clamped})` }}
        />
      </div>
      {hint ? (
        <span
          className={cn(
            "text-[13px] tabular-nums",
            isWarn ? "font-medium text-redpen" : "text-pencil",
          )}
        >
          {hint}
        </span>
      ) : null}
    </div>
  );
}

import type { ReactNode } from "react";
import { cn } from "../lib/cn";
import { Card } from "./card";
import { CountUp } from "./count-up";

export interface MetricCardProps {
  /** 指标名称 */
  label: string;
  /** 指标数值。传数字会从 0 滚动到目标值，传字符串则原样显示 */
  value: number | string;
  /** 数值小数位数，仅当 value 是数字时生效 */
  decimals?: number;
  /** 数值后缀，如「%」「元」，仅当 value 是数字时生效 */
  suffix?: string;
  /** 数值下方补充说明 */
  hint?: string;
  /** 变化方向，只影响说明文字颜色 */
  trend?: "up" | "down" | "flat";
  /** 标签左侧图标 */
  icon?: ReactNode;
  /** 进场错峰序号 */
  index?: number;
  /** 是否为北极星指标，用荧光笔强调 */
  highlight?: boolean;
  className?: string;
}

/**
 * 指标卡。数值 34px、字重 700、等宽数字。
 * highlight 只给北极星指标（主动建议采纳率）用，避免荧光笔被滥用。
 */
export function MetricCard({
  label,
  value,
  decimals = 0,
  suffix = "",
  hint,
  trend = "flat",
  icon,
  index = 0,
  highlight = false,
  className,
}: MetricCardProps) {
  return (
    <Card
      lift
      className={cn("enter-scale px-5 py-5", className)}
      style={{ "--i": index } as React.CSSProperties}
    >
      <div className="mb-2.5 flex items-center gap-1.5 text-[13px] text-pencil">
        {icon}
        <span className={cn(highlight && "highlighter is-on on-amber px-1")}>{label}</span>
      </div>
      <div className="mb-2 text-metric font-bold tracking-[-0.5px] text-ink tabular-nums">
        {typeof value === "number" ? (
          <CountUp value={value} decimals={decimals} suffix={suffix} />
        ) : (
          value
        )}
      </div>
      {hint ? (
        <div
          className={cn(
            "text-[12px] font-semibold",
            trend === "up" && "text-ok",
            trend === "down" && "text-redpen",
            trend === "flat" && "text-pencil",
          )}
        >
          {hint}
        </div>
      ) : null}
    </Card>
  );
}

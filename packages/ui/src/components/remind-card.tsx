import type { ReactNode } from "react";
import { cn } from "../lib/cn";

export interface RemindCardProps {
  /** 卡片顶部小标题，默认「学委提醒」 */
  label?: string;
  /** 标签左侧图标 */
  icon?: ReactNode;
  /** 提醒正文 */
  children: ReactNode;
  className?: string;
}

/**
 * 主动提醒卡。产品最核心的视觉母题。
 * 入场时琥珀底从左到右划入（延迟 300ms），左侧 4px 钢笔蓝竖条从上往下生长。
 * 底色由伪元素承担，卡片本身透明，划入过程中文字始终可读。
 * 只用于「主动提醒」和「重点内容」，不要拿它做普通卡片。
 */
export function RemindCard({ label = "学委提醒", icon, children, className }: RemindCardProps) {
  return (
    <div className={cn("amber-sweep relative rounded-card px-5 py-4", className)}>
      {/* 左侧钢笔蓝竖条，从上往下生长 */}
      <span
        className="line-grow absolute inset-y-0 left-0 w-[4px] rounded-l-card bg-pen"
        aria-hidden="true"
      />
      <div className="on-amber-muted mb-1.5 flex items-center gap-1.5 text-[12px] font-semibold">
        {icon}
        <span>{label}</span>
      </div>
      <div className="on-amber text-[15px] leading-[1.55] font-medium">{children}</div>
    </div>
  );
}

import type { ReactNode } from "react";
import { cn } from "../lib/cn";

export interface EmptyStateProps {
  /** 空状态图标 */
  icon?: ReactNode;
  /** 主标题 */
  title: string;
  /** 补充说明 */
  description?: string;
  /** 引导操作按钮 */
  action?: ReactNode;
  className?: string;
}

/**
 * 空状态。留白充足，不堆装饰；角色插画定稿后可替换 icon 位。
 */
export function EmptyState({ icon, title, description, action, className }: EmptyStateProps) {
  return (
    <div
      className={cn(
        "flex flex-col items-center justify-center gap-3 px-6 py-16 text-center",
        className,
      )}
    >
      {icon ? <div className="text-pencil">{icon}</div> : null}
      <div className="text-[15px] font-semibold text-ink">{title}</div>
      {description ? <div className="max-w-sm text-[13px] text-pencil">{description}</div> : null}
      {action ? <div className="mt-2">{action}</div> : null}
    </div>
  );
}

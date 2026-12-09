import type { HTMLAttributes, ReactNode } from "react";
import { cn } from "../lib/cn";

export interface CardProps extends HTMLAttributes<HTMLDivElement> {
  /** 是否启用悬停微抬（仅可点击卡片开启，避免全站到处在动） */
  lift?: boolean;
}

/**
 * 卡片容器：白底、1px 描边、8px 圆角，默认无阴影。
 */
export function Card({ className, lift = false, ...props }: CardProps) {
  return (
    <div
      className={cn(
        "rounded-card border border-line bg-surface shadow-[0_1px_0_rgba(28,27,25,0.015)]",
        lift && "lift",
        className,
      )}
      {...props}
    />
  );
}

export interface CardHeaderProps extends HTMLAttributes<HTMLHeadingElement> {
  /** 标题左侧图标 */
  icon?: ReactNode;
  /** 标题右侧操作区 */
  extra?: ReactNode;
}

/**
 * 卡片头部：标题 + 右侧操作区，底部带分隔线。
 */
export function CardHeader({ className, icon, extra, children, ...props }: CardHeaderProps) {
  return (
    <div
      className={cn(
        "flex flex-wrap items-center justify-between gap-3 border-b border-line px-4 py-4 sm:flex-nowrap sm:gap-4 sm:px-6",
        className,
      )}
    >
      <h2 className="flex items-center gap-2 text-[16px] font-semibold text-ink" {...props}>
        {icon}
        {children}
      </h2>
      {extra ? <div className="flex items-center gap-2">{extra}</div> : null}
    </div>
  );
}

/**
 * 卡片内容区。
 */
export function CardBody({ className, ...props }: HTMLAttributes<HTMLDivElement>) {
  return <div className={cn("px-4 py-5 sm:px-6", className)} {...props} />;
}

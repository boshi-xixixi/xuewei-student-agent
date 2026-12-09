import type { InputHTMLAttributes, ReactNode } from "react";
import { cn } from "../lib/cn";

export interface InputProps extends InputHTMLAttributes<HTMLInputElement> {
  /** 前置图标，通常是搜索图标 */
  icon?: ReactNode;
}

/**
 * 输入框。1px 描边、6px 圆角，聚焦时描边变钢笔蓝，不加外发光。
 */
export function Input({ className, icon, ...props }: InputProps) {
  if (icon) {
    return (
      <div className="relative flex items-center">
        <span className="pointer-events-none absolute left-3 flex text-pencil">{icon}</span>
        <input
          className={cn(
            "h-9 w-full rounded-btn border border-line-strong bg-surface pr-3 pl-9 text-[13px] text-ink transition-colors duration-(--dur-fast) ease-(--ease-in-out) placeholder:text-pencil focus:border-pen focus:outline-none",
            className,
          )}
          {...props}
        />
      </div>
    );
  }

  return (
    <input
      className={cn(
        "h-9 w-full rounded-btn border border-line-strong bg-surface px-3 text-[13px] text-ink transition-colors duration-(--dur-fast) ease-(--ease-in-out) placeholder:text-pencil focus:border-pen focus:outline-none",
        className,
      )}
      {...props}
    />
  );
}

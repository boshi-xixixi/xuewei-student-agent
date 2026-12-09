import { cn } from "../lib/cn";

export interface AvatarProps {
  /** 显示的文字，角色形象未定稿前用「学」字占位 */
  text?: string;
  size?: "sm" | "md" | "lg";
  className?: string;
}

const sizeClass = {
  sm: "h-7 w-7 text-[12px]",
  md: "h-9 w-9 text-[14px]",
  lg: "h-12 w-12 text-[18px]",
} as const;

/**
 * 头像占位。角色形象未定稿，按设计规范用钢笔蓝圆 + 「学」字。
 * 定稿后只需替换这一个组件。
 */
export function Avatar({ text = "学", size = "md", className }: AvatarProps) {
  return (
    <span
      className={cn(
        "inline-flex shrink-0 items-center justify-center rounded-full bg-pen font-semibold text-white",
        sizeClass[size],
        className,
      )}
      aria-hidden="true"
    >
      {text}
    </span>
  );
}

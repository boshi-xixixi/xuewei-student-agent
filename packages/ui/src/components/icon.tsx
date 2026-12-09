import type { LucideIcon } from "lucide-react";

export interface IconProps {
  /** lucide 图标组件 */
  icon: LucideIcon;
  /** 尺寸档位：sm 18px（行内辅助）/ md 24px（导航正文）/ lg 32px（录音控制） */
  size?: "sm" | "md" | "lg";
  /** 描边粗细，规范统一 1.5px；勾选框里的对勾例外用 2.5px */
  strokeWidth?: number;
  className?: string;
}

const sizeClass = {
  sm: "h-[18px] w-[18px]",
  md: "h-6 w-6",
  lg: "h-8 w-8",
} as const;

/**
 * 图标统一出口。设计规范铁律：
 * 只用线性图标、24×24 网格、1.5px 描边、圆头圆角、无填充、颜色继承 currentColor。
 * 全站禁止用 emoji 当图标，禁止引入第二套图标库。
 */
export function Icon({
  icon: IconComponent,
  size = "md",
  strokeWidth = 1.5,
  className,
}: IconProps) {
  return (
    <IconComponent
      className={`shrink-0 ${sizeClass[size]}${className ? ` ${className}` : ""}`}
      strokeWidth={strokeWidth}
      aria-hidden="true"
    />
  );
}

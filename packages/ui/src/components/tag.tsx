import { cva, type VariantProps } from "class-variance-authority";
import type { HTMLAttributes } from "react";
import { cn } from "../lib/cn";

/**
 * 标签样式变体。11px、字重 600、圆角 3px，只有三色。
 * info：钢笔蓝浅底；warn：荧光琥珀实底；danger：红笔浅底；muted：铅笔灰浅底。
 */
const tagVariants = cva(
  "inline-flex items-center gap-1 rounded-tag px-2 py-[3px] text-tag font-semibold whitespace-nowrap",
  {
    variants: {
      tone: {
        info: "bg-pen-soft text-pen",
        warn: "on-amber bg-amber",
        danger: "bg-redpen-soft text-redpen",
        muted: "bg-line-soft text-pencil",
      },
    },
    defaultVariants: {
      tone: "info",
    },
  },
);

export interface TagProps
  extends HTMLAttributes<HTMLSpanElement>,
    VariantProps<typeof tagVariants> {}

/**
 * 标签。琥珀色只用于提醒与重点，不做普通信息标签。
 */
export function Tag({ className, tone, ...props }: TagProps) {
  return <span className={cn(tagVariants({ tone }), className)} {...props} />;
}

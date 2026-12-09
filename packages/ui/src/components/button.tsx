import { cva, type VariantProps } from "class-variance-authority";
import { type ButtonHTMLAttributes, forwardRef, type ReactNode } from "react";
import { cn } from "../lib/cn";

/**
 * 按钮样式变体。
 * primary：钢笔蓝底白字，主操作；secondary：透明底描边；ghost：无描边，弱操作；danger：红笔，仅异常与破坏性操作。
 */
export const buttonVariants = cva(
  "pressable inline-flex items-center justify-center gap-2 font-semibold whitespace-nowrap select-none disabled:pointer-events-none",
  {
    variants: {
      variant: {
        // 禁用态统一降为中性灰底，避免「蓝底 + 低透明」看起来仍像可点击的主按钮
        primary:
          "bg-pen text-on-pen shadow-[0_1px_2px_rgba(28,27,25,0.08)] hover:brightness-[0.96] disabled:bg-line-strong disabled:text-pencil disabled:shadow-none",
        secondary:
          "bg-transparent text-ink border border-line-strong hover:bg-pen-soft disabled:text-pencil disabled:hover:bg-transparent",
        ghost: "bg-transparent text-pencil hover:text-ink hover:bg-line-soft disabled:opacity-45",
        danger: "bg-redpen text-white hover:brightness-110 disabled:opacity-45",
      },
      size: {
        sm: "h-7 px-2.5 text-[12px] rounded-btn",
        md: "h-9 px-4 text-[13px] rounded-btn",
        lg: "h-11 px-5 text-[15px] rounded-btn",
      },
      block: {
        true: "w-full",
        false: "",
      },
    },
    defaultVariants: {
      variant: "primary",
      size: "md",
      block: false,
    },
  },
);

export interface ButtonProps
  extends ButtonHTMLAttributes<HTMLButtonElement>,
    VariantProps<typeof buttonVariants> {
  /** 按钮前置图标，通常传 lucide 图标 */
  icon?: ReactNode;
}

/**
 * 通用按钮。带按压缩放与涟漪反馈（pressable），所有动效走 token。
 */
export const Button = forwardRef<HTMLButtonElement, ButtonProps>(function Button(
  { className, variant, size, block, icon, children, ...props },
  ref,
) {
  return (
    <button
      ref={ref}
      className={cn(buttonVariants({ variant, size, block }), className)}
      {...props}
    >
      {icon}
      {children}
    </button>
  );
});

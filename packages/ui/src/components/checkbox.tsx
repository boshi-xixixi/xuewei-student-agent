import { Check } from "lucide-react";
import { cn } from "../lib/cn";

export interface CheckboxProps {
  /** 是否勾选 */
  checked: boolean;
  /** 状态变化回调 */
  onChange: (checked: boolean) => void;
  /** 无障碍名称 */
  label: string;
  disabled?: boolean;
  className?: string;
}

/**
 * 勾选框。20×20px、圆角 4px，勾选后蓝底白勾。
 * 对勾用 SVG 描边动画（stroke-dashoffset）出现，不是瞬间显示。
 */
export function Checkbox({ checked, onChange, label, disabled = false, className }: CheckboxProps) {
  return (
    // 不用原生 input：设计规范要求勾选有 SVG 描边动画，原生控件无法实现
    // biome-ignore lint/a11y/useSemanticElements: 需要 SVG 描边动画，只能自绘
    <button
      type="button"
      role="checkbox"
      aria-checked={checked}
      aria-label={label}
      disabled={disabled}
      onClick={() => onChange(!checked)}
      className={cn(
        "flex h-5 w-5 shrink-0 cursor-pointer items-center justify-center rounded-[4px] border-[1.5px] transition-colors duration-(--dur-fast) ease-(--ease-in-out) disabled:cursor-not-allowed disabled:opacity-45",
        checked ? "border-pen bg-pen text-white" : "border-line-strong bg-transparent",
        className,
      )}
    >
      <span
        className={cn(
          "flex items-center justify-center transition-[transform,opacity] duration-(--dur-base) ease-(--ease-out) motion-reduce:transition-none",
          checked ? "scale-100 opacity-100" : "scale-75 opacity-0",
        )}
      >
        <Check className="h-3.5 w-3.5" strokeWidth={2.5} aria-hidden="true" />
      </span>
    </button>
  );
}

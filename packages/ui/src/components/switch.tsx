import { cn } from "../lib/cn";

export interface SwitchProps {
  /** 当前是否开启 */
  checked: boolean;
  /** 状态变化回调 */
  onChange: (checked: boolean) => void;
  /** 无障碍名称，说明这个开关控制什么 */
  label: string;
  /** 是否禁用 */
  disabled?: boolean;
  className?: string;
}

/**
 * 开关。40×22px，圆点 18px，弹性滑动。
 * 圆点位移用 translateX，底色用 background-color，都不触发布局重排。
 */
export function Switch({ checked, onChange, label, disabled = false, className }: SwitchProps) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      aria-label={label}
      disabled={disabled}
      onClick={() => onChange(!checked)}
      className={cn(
        "relative inline-block h-[22px] w-[40px] shrink-0 cursor-pointer rounded-full transition-colors duration-(--dur-base) ease-(--ease-in-out) disabled:cursor-not-allowed disabled:opacity-45",
        checked ? "bg-pen" : "bg-line-strong",
        className,
      )}
    >
      <span
        className={cn(
          "absolute top-[2px] left-[2px] h-[18px] w-[18px] rounded-full bg-white transition-transform duration-(--dur-base) ease-(--ease-spring)",
          checked && "translate-x-[18px]",
        )}
      />
    </button>
  );
}

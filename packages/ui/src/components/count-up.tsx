import { useEffect, useRef, useState } from "react";
import { cn } from "../lib/cn";

export interface CountUpProps {
  /** 目标数值 */
  value: number;
  /** 小数位数 */
  decimals?: number;
  /** 数值后缀，如「%」「元」 */
  suffix?: string;
  /** 动画时长（毫秒），走 --dur-slow 的两倍让大数字滚动更清楚 */
  duration?: number;
  className?: string;
}

/**
 * easeOutExpo 缓动，数字先快后慢停住。
 */
function easeOutExpo(t: number): number {
  return t === 1 ? 1 : 1 - 2 ** (-10 * t);
}

/**
 * 数字滚动。requestAnimationFrame 驱动，从 0 滚到目标值。
 * 容器必须带 tabular-nums，否则滚动时字宽会抖动。
 */
export function CountUp({
  value,
  decimals = 0,
  suffix = "",
  duration = 840,
  className,
}: CountUpProps) {
  const [display, setDisplay] = useState(0);
  const rafRef = useRef<number>(0);

  useEffect(() => {
    // 系统开启「减少动态效果」时直接显示终态，不做滚动
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
      setDisplay(value);
      return;
    }

    const start = performance.now();
    const tick = (now: number) => {
      const progress = Math.min((now - start) / duration, 1);
      setDisplay(value * easeOutExpo(progress));
      if (progress < 1) {
        rafRef.current = requestAnimationFrame(tick);
      }
    };
    rafRef.current = requestAnimationFrame(tick);

    return () => cancelAnimationFrame(rafRef.current);
  }, [value, duration]);

  return (
    <span className={cn("tabular-nums", className)}>
      {display.toFixed(decimals)}
      {suffix}
    </span>
  );
}

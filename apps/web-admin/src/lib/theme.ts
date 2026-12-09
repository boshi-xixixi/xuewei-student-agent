import { useEffect, useState } from "react";

/**
 * 监听系统深浅色偏好。
 * ECharts 是 canvas 绘制，读不到 CSS 变量，需要用这个值显式切换图表配色。
 */
export function useIsDark(): boolean {
  const [isDark, setIsDark] = useState(
    () => window.matchMedia("(prefers-color-scheme: dark)").matches,
  );

  useEffect(() => {
    const media = window.matchMedia("(prefers-color-scheme: dark)");
    const handleChange = (event: MediaQueryListEvent) => setIsDark(event.matches);
    media.addEventListener("change", handleChange);
    return () => media.removeEventListener("change", handleChange);
  }, []);

  return isDark;
}

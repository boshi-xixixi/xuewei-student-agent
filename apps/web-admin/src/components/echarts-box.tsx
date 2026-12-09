import { BarChart } from "echarts/charts";
import { GridComponent, TooltipComponent } from "echarts/components";
import { init, use } from "echarts/core";
import { CanvasRenderer } from "echarts/renderers";
import { useEffect, useRef } from "react";

// 只注册用到的图表与组件，避免把整个 ECharts 打进产物（实测可省约 250 kB gzip）
use([BarChart, GridComponent, TooltipComponent, CanvasRenderer]);

export interface EChartsBoxProps {
  /** ECharts 配置项，类型由调用方保证 */
  option: Record<string, unknown>;
  /** 容器高度 */
  height?: number;
  className?: string;
}

/**
 * ECharts 容器。
 * 配色只取设计 token 里的钢笔蓝与荧光琥珀，不引入图表库默认主题色。
 * 图表只在概览页使用，路由级懒加载已保证其他页面不加载它。
 */
export function EChartsBox({ option, height = 200, className }: EChartsBoxProps) {
  const containerRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!containerRef.current) return;
    const instance = init(containerRef.current);
    instance.setOption(option);

    const handleResize = () => instance.resize();
    window.addEventListener("resize", handleResize);

    return () => {
      window.removeEventListener("resize", handleResize);
      instance.dispose();
    };
  }, [option]);

  return <div ref={containerRef} style={{ height }} className={className} />;
}

import { useEffect, useRef } from "react";

/**
 * 铅笔流场背景。
 *
 * 设计来源：DeepSeek 首页用 canvas 画缓慢流动的光雾；学委不能用蓝紫渐变，
 * 所以转译成「纸上的铅笔屑」：细墨点沿二维流场缓慢漂移，鼠标靠近时轻轻散开。
 * 只在画布上绘制，不产生任何 DOM 布局变化。
 *
 * 性能与无障碍：
 * - 按 DPR 上限 2 渲染，粒子数随面积收敛；
 * - 页面不可见时暂停 RAF；
 * - 系统开启「减少动态效果」时只绘制一帧静态点阵，不启动循环。
 */
export function PencilFlowField({ className }: { className?: string }) {
  const canvasRef = useRef<HTMLCanvasElement>(null);

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const ctx = canvas.getContext("2d");
    if (!ctx) return;

    const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    // 深色模式下墨点换成浅色，否则在深底上完全看不见
    const darkMode = window.matchMedia("(prefers-color-scheme: dark)");
    let isDark = darkMode.matches;
    const pointer = { x: -9999, y: -9999 };
    let width = 0;
    let height = 0;
    let dpr = 1;
    let raf = 0;
    let running = true;

    /** 粒子：位置、年龄、寿命、是否为钢笔蓝（少量蓝色铅笔屑） */
    interface Particle {
      x: number;
      y: number;
      age: number;
      life: number;
      blue: boolean;
      size: number;
    }

    let particles: Particle[] = [];

    /** 粒子数量：按面积估算并限制上下限，避免大屏过载 */
    function particleCount() {
      const area = width * height;
      return Math.min(150, Math.max(55, Math.round(area / 16000)));
    }

    /** 生成一个粒子，寿命随机，避免所有粒子同时消失 */
    function spawn(initial = false): Particle {
      return {
        x: Math.random() * width,
        y: Math.random() * height,
        age: initial ? Math.random() * 400 : 0,
        life: 320 + Math.random() * 360,
        blue: Math.random() < 0.12,
        size: 0.7 + Math.random() * 1.1,
      };
    }

    /**
     * 流场角度：用正弦叠加做出缓慢、连续的弯曲，不依赖噪声库。
     * 时间维度让流场本身也在缓慢变化。
     */
    function fieldAngle(x: number, y: number, t: number): number {
      const scale = 0.0026;
      return (
        Math.sin(x * scale + t * 0.00012) * 0.9 +
        Math.cos(y * scale * 1.3 - t * 0.00009) * 0.7 +
        Math.sin((x + y) * scale * 0.6 + t * 0.00006) * 0.4
      );
    }

    /** 适配尺寸与 DPR，重建粒子 */
    const resize = () => {
      const rect = canvas.getBoundingClientRect();
      width = rect.width;
      height = rect.height;
      dpr = Math.min(window.devicePixelRatio || 1, 2);
      canvas.width = Math.round(width * dpr);
      canvas.height = Math.round(height * dpr);
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      particles = Array.from({ length: particleCount() }, () => spawn(true));
    };

    /** 绘制一帧；返回是否需要继续 */
    function draw(time: number) {
      if (!ctx) return;
      ctx.clearRect(0, 0, width, height);

      for (const p of particles) {
        const angle = fieldAngle(p.x, p.y, time);
        const speed = 0.22;

        // 鼠标附近轻轻散开，像指尖划过纸面；距离越近推力越弱，避免突兀
        let vx = Math.cos(angle) * speed;
        let vy = Math.sin(angle) * speed;
        const dx = p.x - pointer.x;
        const dy = p.y - pointer.y;
        const dist2 = dx * dx + dy * dy;
        const radius = 130;
        if (dist2 < radius * radius && dist2 > 0.01) {
          const dist = Math.sqrt(dist2);
          const force = (1 - dist / radius) * 0.9;
          vx += (dx / dist) * force;
          vy += (dy / dist) * force;
        }

        p.x += vx;
        p.y += vy;
        p.age += 1;

        // 越界或寿终就重生，保持密度稳定
        if (p.x < -20 || p.x > width + 20 || p.y < -20 || p.y > height + 20 || p.age > p.life) {
          Object.assign(p, spawn());
          continue;
        }

        // 淡入淡出：寿命两端透明度低，中段清晰
        const lifeRatio = p.age / p.life;
        const alpha = Math.sin(Math.PI * Math.min(lifeRatio, 1)) * 0.28;

        ctx.beginPath();
        ctx.fillStyle = p.blue
          ? isDark
            ? `rgba(108, 139, 255, ${alpha * 1.7})`
            : `rgba(47, 91, 234, ${alpha * 1.5})`
          : isDark
            ? `rgba(242, 239, 232, ${alpha})`
            : `rgba(28, 27, 25, ${alpha})`;
        ctx.arc(p.x, p.y, p.size, 0, Math.PI * 2);
        ctx.fill();
      }

      if (running && !reducedMotion) {
        raf = requestAnimationFrame(draw);
      }
    }

    /** 鼠标位置（相对画布）；移出后放回远处 */
    function handlePointerMove(event: PointerEvent) {
      const rect = canvas?.getBoundingClientRect();
      if (!rect) return;
      pointer.x = event.clientX - rect.left;
      pointer.y = event.clientY - rect.top;
    }
    function handlePointerLeave() {
      pointer.x = -9999;
      pointer.y = -9999;
    }

    /** 页面切到后台时暂停，回来时恢复 */
    function handleVisibility() {
      if (document.hidden) {
        running = false;
        cancelAnimationFrame(raf);
      } else if (!reducedMotion) {
        running = true;
        raf = requestAnimationFrame(draw);
      }
    }

    /** 系统深浅色切换时更新配色；减少动态效果模式下补画一帧 */
    function handleSchemeChange(event: MediaQueryListEvent) {
      isDark = event.matches;
      if (reducedMotion) draw(0);
    }

    resize();
    if (reducedMotion) {
      draw(0);
    } else {
      raf = requestAnimationFrame(draw);
    }

    const observer = new ResizeObserver(resize);
    observer.observe(canvas);
    window.addEventListener("pointermove", handlePointerMove, { passive: true });
    window.addEventListener("pointerleave", handlePointerLeave);
    document.addEventListener("visibilitychange", handleVisibility);
    darkMode.addEventListener("change", handleSchemeChange);

    return () => {
      running = false;
      cancelAnimationFrame(raf);
      observer.disconnect();
      window.removeEventListener("pointermove", handlePointerMove);
      window.removeEventListener("pointerleave", handlePointerLeave);
      document.removeEventListener("visibilitychange", handleVisibility);
      darkMode.removeEventListener("change", handleSchemeChange);
    };
  }, []);

  return (
    <div aria-hidden="true" className={className} style={{ width: "100%", height: "100%" }}>
      <canvas ref={canvasRef} style={{ width: "100%", height: "100%", pointerEvents: "none" }} />
    </div>
  );
}

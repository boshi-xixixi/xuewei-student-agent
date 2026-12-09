import { type ReactNode, useEffect, useRef, useState } from "react";

export interface RevealProps {
  children: ReactNode;
  /** 延迟（毫秒），用于同组内容轻微错峰 */
  delay?: number;
  className?: string;
}

/**
 * 滚动进入视口时显示内容。
 * 仅用于区块级内容，不逐张卡片播放；不支持观察器或偏好减少动态时直接显示。
 */
export function Reveal({ children, delay = 0, className }: RevealProps) {
  const ref = useRef<HTMLDivElement>(null);
  const [visible, setVisible] = useState(false);

  useEffect(() => {
    const node = ref.current;
    if (!node) return;

    // 减少动态效果时不等待滚动，也不执行位移过渡
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
      setVisible(true);
      return;
    }

    // 不支持 IntersectionObserver 时直接显示，避免内容永久隐藏
    if (!("IntersectionObserver" in window)) {
      setVisible(true);
      return;
    }

    const observer = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) {
          if (entry.isIntersecting) {
            setVisible(true);
            observer.disconnect();
          }
        }
      },
      { threshold: 0.08, rootMargin: "0px 0px -32px 0px" },
    );

    observer.observe(node);
    return () => observer.disconnect();
  }, []);

  return (
    <div
      ref={ref}
      className={`reveal${visible ? " is-visible" : ""}${className ? ` ${className}` : ""}`}
      style={{ transitionDelay: visible ? `${delay}ms` : "0ms" }}
    >
      {children}
    </div>
  );
}

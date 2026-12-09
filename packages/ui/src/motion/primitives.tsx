import { domAnimation, LazyMotion, MotionConfig, m } from "motion/react";
import {
  Children,
  cloneElement,
  createContext,
  isValidElement,
  type ReactNode,
  useContext,
  useId,
} from "react";

/** 列表错峰间隔由容器统一传给子项，超过第 5 项不再继续增加延迟。 */
const StaggerDelayContext = createContext(0.036);

/**
 * 全局动效配置。
 * - LazyMotion + domAnimation：只打包用到的动效特性（透明度与位移），
 *   比直接用 motion 组件省约 30 kB gzip，学生端首屏更轻。
 * - reducedMotion="user"：跟随系统「减少动态效果」偏好，
 *   开启后自动跳过位移与缩放，只保留透明度变化。
 */
export function MotionProvider({ children }: { children: ReactNode }) {
  return (
    <LazyMotion features={domAnimation}>
      <MotionConfig reducedMotion="user">{children}</MotionConfig>
    </LazyMotion>
  );
}

export interface PageTransitionProps {
  /** 页面内容 */
  children: ReactNode;
  /** 路由 key，切换时触发退场与进场 */
  routeKey: string;
  className?: string;
}

/**
 * 页面切换：淡入 + 轻微上浮 6px，280ms 内完成。
 * 只动 opacity 与 transform，不触发布局重排，避免高频导航产生等待感。
 */
export function PageTransition({ children, routeKey, className }: PageTransitionProps) {
  return (
    <m.div
      key={routeKey}
      className={className}
      initial={{ opacity: 0, y: 6 }}
      animate={{ opacity: 1, y: 0 }}
      transition={{ duration: 0.28, ease: [0.2, 0, 0, 1] }}
    >
      {children}
    </m.div>
  );
}

export interface StaggerProps {
  children: ReactNode;
  /** 错峰间隔（秒），最大 0.036s，避免长列表等待。 */
  stagger?: number;
  className?: string;
}

/**
 * 列表错峰容器。配合 StaggerItem 使用，只给前 5 项增加延迟，
 * 后续项目立即跟随最后一批出现，避免长列表等待。
 */
export function Stagger({ children, stagger = 0.036, className }: StaggerProps) {
  const id = useId();
  const items = Children.toArray(children);
  return (
    <m.div
      className={className}
      initial="hidden"
      animate="visible"
      variants={{ hidden: {}, visible: {} }}
      data-stagger-id={id}
    >
      <StaggerDelayContext.Provider value={Math.min(stagger, 0.036)}>
        {items.map((child, index) =>
          isValidElement<StaggerItemProps>(child)
            ? cloneElement(child, { index: child.props.index ?? index })
            : child,
        )}
      </StaggerDelayContext.Provider>
    </m.div>
  );
}

export interface StaggerItemProps {
  children: ReactNode;
  className?: string;
  /** 由 Stagger 自动注入；单独使用时也可显式指定。 */
  index?: number;
}

/**
 * 列表错峰项：淡入 + 轻微上浮 8px。
 * 使用自定义延迟而不是 staggerChildren，才能把长列表延迟封顶。
 */
export function StaggerItem({ children, className, index = 0 }: StaggerItemProps) {
  const stagger = useContext(StaggerDelayContext);
  return (
    <m.div
      className={className}
      initial={{ opacity: 0, y: 8 }}
      animate={{ opacity: 1, y: 0 }}
      transition={{
        duration: 0.22,
        delay: stagger * Math.min(index, 4),
        ease: [0.2, 0, 0, 1],
      }}
    >
      {children}
    </m.div>
  );
}

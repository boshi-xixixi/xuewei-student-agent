import { cn } from "../lib/cn";

export interface SkeletonProps {
  className?: string;
}

/**
 * 骨架屏。灰色渐变横向流动，只动 background-position。
 */
export function Skeleton({ className }: SkeletonProps) {
  return <div className={cn("skeleton", className)} aria-hidden="true" />;
}

/**
 * 列表骨架：若干条等高占位，避免加载时布局跳动。
 */
export function SkeletonList({ rows = 4 }: { rows?: number }) {
  return (
    <div className="flex flex-col gap-3" role="status" aria-busy="true" aria-label="加载中">
      {Array.from({ length: rows }, (_, i) => (
        // 骨架屏是纯占位，顺序固定且不会重排，用下标做 key 没有副作用
        // biome-ignore lint/suspicious/noArrayIndexKey: 占位项顺序固定，不会重排
        <Skeleton key={i} className="h-14 w-full rounded-card" />
      ))}
    </div>
  );
}

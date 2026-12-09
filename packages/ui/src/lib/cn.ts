import { type ClassValue, clsx } from "clsx";
import { twMerge } from "tailwind-merge";

/**
 * 合并 className：先用 clsx 处理条件类名，再用 tailwind-merge 消解冲突的原子类。
 * 后传入的类名优先级更高，便于在业务侧覆盖组件默认样式。
 */
export function cn(...inputs: ClassValue[]): string {
  return twMerge(clsx(inputs));
}

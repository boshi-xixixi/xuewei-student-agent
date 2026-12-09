import { QueryClientProvider } from "@tanstack/react-query";
import type { ReactNode } from "react";
import { queryClient } from "../lib/query";

/**
 * 登录、协议和工作台共用的数据缓存。
 * 动效与 toast 只在工作台外壳加载，避免公开登录页也下载这些代码。
 */
export function DataProviders({ children }: { children: ReactNode }) {
  return <QueryClientProvider client={queryClient}>{children}</QueryClientProvider>;
}

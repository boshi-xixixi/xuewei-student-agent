import { Outlet } from "@tanstack/react-router";
import { DataProviders } from "./data-providers";

/**
 * 登录、找回密码与协议页的数据层边界。
 * 只有这些公开页面会加载 React Query；产品介绍页保持零查询依赖。
 */
export function PublicLayout() {
  return (
    <DataProviders>
      <Outlet />
    </DataProviders>
  );
}

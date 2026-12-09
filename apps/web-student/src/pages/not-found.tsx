import { tokenStore } from "@xuewei/api-client";
import { PageState } from "../components/page-state";

/**
 * 未知网址与未匹配路由的统一页面。
 * 不展示数字错误码；游客回产品首页，已登录用户优先回到今日。
 */
export function NotFoundPage() {
  const authenticated = tokenStore.isAuthenticated;
  return (
    <PageState
      kind="not-found"
      homeTo={authenticated ? "/today" : "/"}
      homeLabel={authenticated ? "回到今日" : "回到产品首页"}
    />
  );
}

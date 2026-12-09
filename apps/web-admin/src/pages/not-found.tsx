import { Link } from "@tanstack/react-router";

/**
 * 管理端未知网址提示。
 * 不展示 404 或路由默认英文错误；提供返回概览与登录页的明确出口。
 */
export function NotFoundPage() {
  return (
    <main className="flex min-h-[70vh] items-center justify-center px-6">
      <section className="w-full max-w-lg border-t border-line-strong pt-8 text-center">
        <p className="mb-4 text-[11px] font-semibold tracking-[0.18em] text-pencil">
          学委 · 管理控制台
        </p>
        <h1 className="text-[34px] font-semibold tracking-[-0.04em] text-ink">
          这个地址不在控制台里
        </h1>
        <p className="mx-auto mt-4 max-w-md text-[13px] leading-[1.9] text-pencil">
          链接可能已经失效，或页面已经移动。请从左侧导航重新进入；如果是从其他系统跳转过来的，请核对链接是否完整。
        </p>
        <div className="mt-7 flex flex-wrap justify-center gap-2">
          <Link
            to="/"
            className="inline-flex h-10 items-center rounded-btn bg-pen px-5 text-[13px] font-semibold text-on-pen"
          >
            返回概览
          </Link>
          <Link
            to="/login"
            className="inline-flex h-10 items-center rounded-btn border border-line-strong px-5 text-[13px] text-ink"
          >
            重新登录
          </Link>
        </div>
      </section>
    </main>
  );
}

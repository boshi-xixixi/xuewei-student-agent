import { Link } from "@tanstack/react-router";
import type { ReactNode } from "react";
import { XueweiMascot } from "./xuewei-mascot";

/** 登录与注册页共用的品牌文案。 */
interface AuthBrandPanelProps {
  title: ReactNode;
  description: ReactNode;
}

/**
 * 桌面端认证页左侧品牌区。
 * 保留登录页已有的提醒纸和荧光笔视觉，只允许标题与说明随页面变化。
 */
export function AuthBrandPanel({ title, description }: AuthBrandPanelProps) {
  return (
    <aside className="relative hidden overflow-hidden border-r border-line bg-[color-mix(in_srgb,var(--surface)_72%,var(--paper))] lg:flex lg:flex-col lg:justify-between lg:px-14 lg:py-12">
      <span className="page-line" aria-hidden="true" />

      <Link to="/" className="relative z-10 flex items-center gap-2.5 self-start">
        <XueweiMascot size={36} />
        <span className="font-display text-[21px] font-semibold tracking-[0.02em]">学委</span>
      </Link>

      <div className="relative z-10 max-w-md">
        <h1 className="font-display text-[44px] leading-[1.22] font-semibold tracking-[-0.05em]">
          {title}
        </h1>
        <p className="mt-5 text-[15px] leading-[1.75] text-pencil">{description}</p>

        <div className="mt-9 max-w-[420px] rounded-card border border-line bg-surface p-4 shadow-[0_14px_36px_rgba(28,27,25,0.05)]">
          <div className="amber-sweep relative overflow-hidden rounded-btn px-4 py-3">
            <span
              className="line-grow absolute inset-y-0 left-0 w-[3px] bg-pen"
              aria-hidden="true"
            />
            <p className="on-amber-muted text-[11px] font-semibold">学委提醒 · 14:30</p>
            <p className="on-amber mt-1 text-[13px] leading-[1.6] font-medium">
              机器学习导论 10 分钟后开始，二教 105。
            </p>
          </div>
        </div>
      </div>

      <p className="relative z-10 text-[12px] text-pencil">
        不打小报告 · 只对你负责 · 每天最多 3 条提醒
      </p>
    </aside>
  );
}

/**
 * 窄屏认证页顶部品牌标识；桌面端由 AuthBrandPanel 展示完整品牌区。
 */
export function AuthMobileBrand() {
  return (
    <div className="mb-8 flex items-center gap-2.5 lg:hidden">
      <XueweiMascot size={38} />
      <span className="font-display text-[22px] font-semibold tracking-[0.02em]">学委</span>
    </div>
  );
}

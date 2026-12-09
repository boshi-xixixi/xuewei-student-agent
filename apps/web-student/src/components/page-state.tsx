import { Link } from "@tanstack/react-router";
import { ApiError, tokenStore } from "@xuewei/api-client";
import { Button, Icon } from "@xuewei/ui";
import { buttonVariants } from "@xuewei/ui/components/button";
import {
  ArrowLeft,
  Compass,
  FileQuestion,
  Home,
  LockKeyhole,
  RotateCcw,
  WifiOff,
} from "lucide-react";
import type { ReactNode } from "react";

/** 页面异常的语义类型，决定插图与默认文案 */
export type PageStateKind = "not-found" | "missing" | "network" | "error" | "forbidden";

export interface PageStateProps {
  /** 异常类型：地址不存在 / 内容不存在 / 网络问题 / 系统异常 / 无权限 */
  kind?: PageStateKind;
  title?: string;
  description?: string;
  /** 次要操作，通常返回上一级列表 */
  backTo?: string;
  backLabel?: string;
  /** 主操作的自定义链接；不传时按登录状态选择产品首页或今日 */
  homeTo?: "/" | "/today";
  homeLabel?: string;
  /** 传入后显示“重新加载”按钮 */
  onRetry?: () => void;
  /** 传入后显示“刷新页面”次要按钮，用于懒加载资源失败 */
  onReload?: () => void;
  /** 开发环境诊断信息，生产页面不展示 */
  diagnostic?: unknown;
  /** 嵌入工作台内容区时使用，不占满整个视口 */
  embedded?: boolean;
  children?: ReactNode;
}

const STATE_CONTENT: Record<
  PageStateKind,
  { title: string; description: string; icon: typeof FileQuestion }
> = {
  "not-found": {
    title: "这一页不在课表里",
    description: "地址可能输入有误，或页面已经移动。你的学习资料和待办都还在原来的地方。",
    icon: Compass,
  },
  missing: {
    title: "找不到这份内容",
    description: "它可能已经被删除、移动，或当前账号没有查看权限。可以返回列表重新选择。",
    icon: FileQuestion,
  },
  network: {
    title: "暂时没有连上",
    description: "请检查网络连接后重试。已经保存的内容不会因为这次加载失败而丢失。",
    icon: WifiOff,
  },
  error: {
    title: "这一页暂时没打开",
    description: "可能是网络波动，或刚刚发布了新版本。可以先重试，仍失败时刷新页面。",
    icon: RotateCcw,
  },
  forbidden: {
    title: "没有查看权限",
    description: "这份内容不属于当前账号。请返回自己的列表，或联系管理员确认访问权限。",
    icon: LockKeyhole,
  },
};

/**
 * 把接口异常转成学生能理解的中文，不展示 HTTP 数字、英文堆栈或内部错误码。
 * 后端已有明确中文 message 时优先沿用，避免覆盖具体的业务限制。
 */
export function friendlyErrorMessage(error: unknown, fallback = "请稍后重试。"): string {
  if (error instanceof ApiError) {
    if (error.status === 401 || error.status === 403) {
      return "登录状态或访问权限可能已变化，请重新登录后再试。";
    }
    if (error.status === 404) {
      return "内容可能已被删除、移动，或当前账号没有查看权限。";
    }
    if (error.status === 429) {
      return "当前操作有些频繁，请稍等一会儿再试。";
    }
    if (error.status >= 500 || error.status === 0) {
      return "服务暂时没有响应，请稍后重试。已保存的数据不受影响。";
    }
    // 仅展示后端明确返回的可读中文；HTML 网关错误、HTTP_500 等一律走兜底。
    if (/[\u4e00-\u9fff]/.test(error.message)) return error.message;
    return fallback;
  }
  if (error instanceof TypeError) {
    return "网络连接似乎不稳定，请检查网络后重试。";
  }
  if (error instanceof Error && /[\u4e00-\u9fff]/.test(error.message)) return error.message;
  return fallback;
}

/**
 * 统一的页面异常状态。
 * 不把 404、500、Not Found 等技术信息作为视觉内容；始终给出返回路径或重试动作。
 */
export function PageState({
  kind = "error",
  title,
  description,
  backTo,
  backLabel = "返回上一页",
  homeTo,
  homeLabel,
  onRetry,
  onReload,
  diagnostic,
  embedded = false,
  children,
}: PageStateProps) {
  const defaults = STATE_CONTENT[kind];
  const IconComponent = defaults.icon;
  const destination = homeTo ?? (tokenStore.isAuthenticated ? "/today" : "/");
  const isPublicHome = destination === "/";
  const finalHomeLabel = homeLabel ?? (isPublicHome ? "回到产品首页" : "回到今日");
  const hasHomeAction = !onRetry;

  return (
    <section
      className={`page-state${embedded ? " page-state-embedded" : ""}`}
      role={kind === "error" || kind === "network" ? "alert" : undefined}
      aria-labelledby="page-state-title"
    >
      <div className="page-state-orbit" aria-hidden="true">
        <span />
        <Icon icon={IconComponent} size="lg" strokeWidth={1.4} />
      </div>
      <p className="page-state-kicker">学委 · 学习桌面</p>
      <h1 id="page-state-title" className="page-state-title">
        {title ?? defaults.title}
      </h1>
      <p className="page-state-description">{description ?? defaults.description}</p>
      {children}
      {import.meta.env.DEV && diagnostic ? (
        <p className="page-state-diagnostic">
          {diagnostic instanceof Error ? diagnostic.message : String(diagnostic)}
        </p>
      ) : null}
      <div className="page-state-actions">
        {onRetry ? (
          <Button size="md" onClick={onRetry} icon={<Icon icon={RotateCcw} size="sm" />}>
            重新加载
          </Button>
        ) : hasHomeAction ? (
          <Link to={destination} className={buttonVariants({ size: "md" })}>
            <Icon icon={isPublicHome ? Home : Compass} size="sm" />
            {finalHomeLabel}
          </Link>
        ) : null}
        {onReload ? (
          <Button size="md" variant="secondary" onClick={onReload}>
            刷新页面
          </Button>
        ) : null}
        {backTo ? (
          <Link to={backTo} className={buttonVariants({ size: "md", variant: "secondary" })}>
            <Icon icon={ArrowLeft} size="sm" />
            {backLabel}
          </Link>
        ) : null}
        {!onRetry && !onReload && !backTo && !isPublicHome ? (
          <Link to="/" className={buttonVariants({ size: "md", variant: "ghost" })}>
            了解学委
          </Link>
        ) : null}
      </div>
    </section>
  );
}

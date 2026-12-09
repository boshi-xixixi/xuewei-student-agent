import { useQuery } from "@tanstack/react-query";
import { request } from "@xuewei/api-client";
import { Button, Card, CardHeader, EmptyState, Icon, Input, SkeletonList, Tag } from "@xuewei/ui";
import { ScrollText, Search } from "lucide-react";
import { useState } from "react";
import { formatTimeWithSeconds, stringifyProps } from "../lib/format";

/** 常用审计操作的中文名称；未知 action 保留原始值，避免隐藏新增操作。 */
const ACTION_LABELS: Record<string, string> = {
  "user.reset_password": "重置密码",
  "user.update": "修改用户",
  "flag.update": "修改全局开关",
  "feedback.update": "处理反馈",
};

/** 目标类型的中文标签。 */
const TARGET_LABELS: Record<string, string> = {
  user: "用户",
  flag: "全局开关",
  feedback: "反馈",
};

/**
 * 管理员审计日志页。
 * 支持按精确操作名、目标类型和目标 ID 筛选；元数据仅以单行 JSON 展示。
 * 后端保证不记录密码、哈希或令牌，前端也不提供可能绕过权限的管理员筛选输入。
 */
export function AuditLogsPage() {
  const [action, setAction] = useState("");
  const [targetType, setTargetType] = useState("");
  const [targetId, setTargetId] = useState("");
  const [page, setPage] = useState(1);

  const logs = useQuery({
    queryKey: ["admin", "audit-logs", action, targetType, targetId, page],
    queryFn: () =>
      request("get", "/api/admin/audit-logs", {
        query: {
          action: action || undefined,
          target_type: targetType || undefined,
          target_id: targetId || undefined,
          page,
          page_size: 20,
        },
      }),
  });

  return (
    <div className="flex flex-col gap-8">
      <header>
        <h1 className="text-page-title font-bold tracking-[-0.4px] text-ink">审计日志</h1>
        <p className="mt-1.5 text-[14px] text-pencil">
          管理员的账号、开关和反馈操作记录 · 共 {logs.data?.meta.total ?? 0} 条
        </p>
      </header>

      <Card>
        <CardHeader
          extra={
            <div className="flex flex-wrap items-center justify-end gap-2">
              <Input
                value={action}
                onChange={(event) => {
                  setAction(event.target.value);
                  setPage(1);
                }}
                placeholder="操作名，如 user.update"
                icon={<Icon icon={Search} size="sm" />}
                className="w-[190px]"
                aria-label="按操作名筛选"
              />
              <select
                value={targetType}
                onChange={(event) => {
                  setTargetType(event.target.value);
                  setPage(1);
                }}
                aria-label="按目标类型筛选"
                className="h-9 rounded-btn border border-line-strong bg-surface px-3 text-[13px] text-ink focus:border-pen focus:outline-none"
              >
                <option value="">全部目标</option>
                <option value="user">用户</option>
                <option value="flag">全局开关</option>
                <option value="feedback">反馈</option>
              </select>
              <Input
                value={targetId}
                onChange={(event) => {
                  setTargetId(event.target.value);
                  setPage(1);
                }}
                placeholder="目标 ID"
                className="w-[210px]"
                aria-label="按目标 ID 筛选"
              />
            </div>
          }
        >
          操作记录
        </CardHeader>

        {logs.isLoading ? (
          <div className="p-6">
            <SkeletonList rows={5} />
          </div>
        ) : logs.isError ? (
          <p role="alert" className="px-6 py-8 text-center text-[13px] text-redpen">
            {logs.error instanceof Error ? logs.error.message : "审计日志加载失败"}
          </p>
        ) : logs.data && logs.data.items.length > 0 ? (
          <>
            <div className="overflow-x-auto">
              <table className="w-full border-collapse">
                <thead>
                  <tr className="border-b border-line bg-table-head">
                    <th className="px-6 py-3 text-left text-[12px] font-semibold whitespace-nowrap text-pencil">
                      时间
                    </th>
                    <th className="px-6 py-3 text-left text-[12px] font-semibold whitespace-nowrap text-pencil">
                      操作
                    </th>
                    <th className="px-6 py-3 text-left text-[12px] font-semibold whitespace-nowrap text-pencil">
                      目标
                    </th>
                    <th className="px-6 py-3 text-left text-[12px] font-semibold text-pencil">
                      元数据
                    </th>
                    <th className="px-6 py-3 text-left text-[12px] font-semibold whitespace-nowrap text-pencil">
                      来源 IP
                    </th>
                  </tr>
                </thead>
                <tbody>
                  {logs.data.items.map((log) => (
                    <tr
                      key={log.id}
                      className="border-b border-line-soft last:border-b-0 hover:bg-row-hover"
                    >
                      <td className="px-6 py-3.5 text-[13px] whitespace-nowrap text-ink tabular-nums">
                        {formatTimeWithSeconds(log.created_at)}
                      </td>
                      <td className="px-6 py-3.5">
                        <Tag tone="info">{ACTION_LABELS[log.action] ?? log.action}</Tag>
                        <span className="mt-1 block font-mono text-[11px] text-pencil">
                          {log.action}
                        </span>
                      </td>
                      <td className="px-6 py-3.5 text-[13px] text-pencil">
                        {TARGET_LABELS[log.target_type ?? ""] ?? log.target_type ?? "—"}
                        <span
                          className="mt-0.5 block max-w-[180px] truncate font-mono text-[11px]"
                          title={log.target_id ?? undefined}
                        >
                          {log.target_id ?? "—"}
                        </span>
                      </td>
                      <td className="max-w-[360px] px-6 py-3.5">
                        <span className="block break-words text-[12px] leading-[1.6] text-pencil">
                          {stringifyProps(log.meta) || "—"}
                        </span>
                        <span
                          className="mt-0.5 block font-mono text-[10px] text-pencil"
                          title={log.admin_id}
                        >
                          管理员 {log.admin_id.slice(0, 8)}…
                        </span>
                      </td>
                      <td className="px-6 py-3.5 text-[12px] whitespace-nowrap text-pencil tabular-nums">
                        {log.request_ip ?? "—"}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>

            <div className="flex items-center justify-between px-6 py-4 text-[13px] text-pencil">
              <span className="tabular-nums">
                第 {logs.data.meta.page} 页 · 共 {logs.data.meta.total} 条
              </span>
              <div className="flex gap-2">
                <Button
                  variant="secondary"
                  size="sm"
                  disabled={page <= 1}
                  onClick={() => setPage((current) => Math.max(1, current - 1))}
                >
                  上一页
                </Button>
                <Button
                  variant="secondary"
                  size="sm"
                  disabled={page * logs.data.meta.page_size >= logs.data.meta.total}
                  onClick={() => setPage((current) => current + 1)}
                >
                  下一页
                </Button>
              </div>
            </div>
          </>
        ) : (
          <EmptyState
            icon={<Icon icon={ScrollText} size="lg" />}
            title="没有匹配的审计记录"
            description="调整操作名、目标类型或目标 ID；尚未发生的管理操作不会凭空生成日志。"
          />
        )}
      </Card>
    </div>
  );
}

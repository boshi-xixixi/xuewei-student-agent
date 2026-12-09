import { useQuery } from "@tanstack/react-query";
import { request } from "@xuewei/api-client";
import {
  Card,
  CardBody,
  CardHeader,
  EmptyState,
  Icon,
  MetricCard,
  SkeletonList,
  Tag,
} from "@xuewei/ui";
import { AlertTriangle, Bug, ServerCrash } from "lucide-react";
import { useState } from "react";
import { formatDateTime } from "../lib/format";

type DayWindow = 1 | 7 | 30;

/** 错误看板：只展示脱敏元数据，不展示请求正文或用户内容。 */
export function ErrorsPage() {
  const [days, setDays] = useState<DayWindow>(7);
  const [source, setSource] = useState<"" | "server" | "client">("");
  const [path, setPath] = useState("");
  const [page, setPage] = useState(1);

  const summary = useQuery({
    queryKey: ["admin", "errors", "summary", days],
    queryFn: () => request("get", "/api/admin/errors/summary", { query: { days } }),
    refetchInterval: 30_000,
  });
  const logs = useQuery({
    queryKey: ["admin", "errors", "list", days, source, path, page],
    queryFn: () =>
      request("get", "/api/admin/errors", {
        query: { days, source: source || undefined, path: path || undefined, page, page_size: 20 },
      }),
    refetchInterval: 30_000,
  });

  const data = summary.data;
  const totalPages = logs.data ? Math.max(1, Math.ceil(logs.data.meta.total / 20)) : 1;

  return (
    <div className="flex flex-col gap-8">
      <header className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h1 className="text-page-title font-bold tracking-[-0.4px] text-ink">错误看板</h1>
          <p className="mt-1.5 text-[14px] text-pencil">
            服务端异常与 Web 运行错误；每 30 秒刷新，不记录请求正文、查询串、令牌或用户内容。
          </p>
        </div>
        <fieldset className="flex rounded-btn border border-line p-0.5" aria-label="统计时间范围">
          {([1, 7, 30] as const).map((value) => (
            <button
              key={value}
              type="button"
              onClick={() => {
                setDays(value);
                setPage(1);
              }}
              className={`h-8 rounded px-3 text-[12px] ${days === value ? "bg-pen-soft font-semibold text-pen" : "text-pencil"}`}
            >
              近 {value} 天
            </button>
          ))}
        </fieldset>
      </header>

      {summary.isLoading ? <SkeletonList rows={3} /> : null}
      {summary.isError ? (
        <Card className="p-6 text-[13px] text-redpen">错误统计加载失败，请稍后重试。</Card>
      ) : null}

      {data ? (
        <>
          <div className="grid grid-cols-1 gap-4 min-[420px]:grid-cols-3">
            <MetricCard
              index={0}
              highlight={data.total > 0}
              icon={<Icon icon={AlertTriangle} size="sm" />}
              label="错误总数"
              value={data.total}
              hint={`近 ${days} 天`}
            />
            <MetricCard
              index={1}
              icon={<Icon icon={ServerCrash} size="sm" />}
              label="服务端错误"
              value={data.server_errors}
              hint="5xx 与未处理异常"
            />
            <MetricCard
              index={2}
              icon={<Icon icon={Bug} size="sm" />}
              label="前端错误"
              value={data.client_errors}
              hint="Web 运行时与接口异常"
            />
          </div>

          <div className="grid gap-5 lg:grid-cols-2">
            <Card>
              <CardHeader>高频路径</CardHeader>
              <CardBody className="p-0">
                {data.top_paths.length === 0 ? (
                  <p className="p-6 text-[13px] text-pencil">当前窗口没有错误。</p>
                ) : (
                  data.top_paths.map((item) => (
                    <button
                      key={item.path}
                      type="button"
                      onClick={() => {
                        setPath(item.path);
                        setPage(1);
                      }}
                      title="点击筛选下方错误明细"
                      className="flex w-full items-center justify-between gap-4 border-b border-line-soft px-6 py-3 text-left last:border-b-0 hover:bg-row-hover"
                    >
                      <span className="min-w-0 truncate font-mono text-[12px] text-ink">
                        {item.path}
                      </span>
                      <span className="shrink-0 text-[13px] font-semibold tabular-nums text-redpen">
                        {item.count}
                      </span>
                    </button>
                  ))
                )}
              </CardBody>
            </Card>
            <Card>
              <CardHeader>状态码分布</CardHeader>
              <CardBody className="flex flex-wrap gap-2">
                {data.status_counts.length === 0 ? (
                  <span className="text-[13px] text-pencil">暂无状态码。</span>
                ) : (
                  data.status_counts.map((item) => (
                    <Tag key={item.status_code} tone={item.status_code >= 500 ? "danger" : "muted"}>
                      {item.status_code} · {item.count}
                    </Tag>
                  ))
                )}
              </CardBody>
            </Card>
          </div>
        </>
      ) : null}

      <Card>
        <CardHeader
          extra={
            <div className="flex items-center gap-2">
              {path ? (
                <button
                  type="button"
                  className="rounded-btn border border-line px-2.5 py-1.5 text-[11px] text-pencil hover:text-ink"
                  onClick={() => {
                    setPath("");
                    setPage(1);
                  }}
                >
                  路径：{path} ×
                </button>
              ) : null}
              <select
                aria-label="错误来源"
                value={source}
                onChange={(event) => {
                  setSource(event.target.value as "" | "server" | "client");
                  setPage(1);
                }}
                className="h-9 rounded-btn border border-line-strong bg-surface px-2 text-[12px] text-ink"
              >
                <option value="">全部来源</option>
                <option value="server">服务端</option>
                <option value="client">前端</option>
              </select>
            </div>
          }
        >
          错误明细
        </CardHeader>
        {logs.isLoading ? (
          <div className="p-6">
            <SkeletonList rows={5} />
          </div>
        ) : logs.data && logs.data.items.length > 0 ? (
          <>
            <div className="overflow-x-auto">
              <table className="w-full min-w-[860px] border-collapse">
                <thead>
                  <tr className="border-b border-line bg-table-head text-left text-[12px] text-pencil">
                    <th className="px-5 py-3 font-semibold">时间</th>
                    <th className="px-5 py-3 font-semibold">来源/状态</th>
                    <th className="px-5 py-3 font-semibold">路径与摘要</th>
                    <th className="px-5 py-3 font-semibold">请求编号</th>
                  </tr>
                </thead>
                <tbody>
                  {logs.data.items.map((item) => (
                    <tr
                      key={item.id}
                      className="border-b border-line-soft align-top last:border-b-0"
                    >
                      <td className="whitespace-nowrap px-5 py-3 text-[11px] text-pencil tabular-nums">
                        {formatDateTime(item.created_at)}
                      </td>
                      <td className="px-5 py-3">
                        <div className="flex flex-col items-start gap-1">
                          <Tag tone={item.source === "server" ? "danger" : "warn"}>
                            {item.source === "server" ? "服务端" : "前端"} · {item.status_code}
                          </Tag>
                          <span className="text-[11px] text-pencil">{item.platform}</span>
                        </div>
                      </td>
                      <td className="max-w-[480px] px-5 py-3">
                        <p className="break-all font-mono text-[12px] text-ink">
                          {item.method ? `${item.method} ` : ""}
                          {item.path}
                        </p>
                        <p className="mt-1 break-words text-[12px] leading-relaxed text-pencil">
                          {item.error_type ? `${item.error_type}: ` : ""}
                          {item.message || item.code}
                        </p>
                      </td>
                      <td className="px-5 py-3">
                        <span className="break-all font-mono text-[11px] text-pencil">
                          {item.request_id ?? "—"}
                        </span>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <div className="flex items-center justify-between gap-3 px-5 py-4 text-[12px] text-pencil">
              <span>
                共 {logs.data.meta.total} 条 · 第 {page}/{totalPages} 页
              </span>
              <div className="flex gap-2">
                <button
                  type="button"
                  className="rounded-btn border border-line px-3 py-1.5 disabled:opacity-40"
                  disabled={page <= 1}
                  onClick={() => setPage((value) => value - 1)}
                >
                  上一页
                </button>
                <button
                  type="button"
                  className="rounded-btn border border-line px-3 py-1.5 disabled:opacity-40"
                  disabled={page >= totalPages}
                  onClick={() => setPage((value) => value + 1)}
                >
                  下一页
                </button>
              </div>
            </div>
          </>
        ) : (
          <EmptyState
            icon={<Icon icon={ServerCrash} size="lg" />}
            title="暂无错误记录"
            description="当前筛选条件下没有错误，服务运行正常。"
          />
        )}
      </Card>
    </div>
  );
}

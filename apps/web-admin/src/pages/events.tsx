import { useQuery } from "@tanstack/react-query";
import { request } from "@xuewei/api-client";
import { Button, Card, CardHeader, EmptyState, Icon, Input, SkeletonList, Tag } from "@xuewei/ui";
import { Activity, Download, Search } from "lucide-react";
import { useState } from "react";
import { formatTimeWithSeconds, stringifyProps } from "../lib/format";

/**
 * 事件浏览页：按事件名、用户筛选，查看埋点原始数据。
 * 导出用当前页数据生成 CSV，不额外调接口。
 */
export function EventsPage() {
  const [name, setName] = useState("");
  const [userId, setUserId] = useState("");
  const [page, setPage] = useState(1);

  const events = useQuery({
    queryKey: ["admin", "events", name, userId, page],
    queryFn: () =>
      request("get", "/api/admin/events", {
        query: {
          name: name || undefined,
          user_id: userId || undefined,
          page,
          page_size: 20,
        },
      }),
  });

  /**
   * 把当前页事件导出成 CSV 并触发下载。
   */
  const handleExport = () => {
    const items = events.data?.items ?? [];
    const header = ["时间", "用户", "事件名", "平台", "属性"];
    const rows = items.map((event) => [
      event.ts,
      event.user_id ?? "",
      event.name,
      event.platform,
      stringifyProps(event.props),
    ]);
    const csv = [header, ...rows]
      .map((row) => row.map((cell) => `"${String(cell).replace(/"/g, '""')}"`).join(","))
      .join("\n");

    const blob = new Blob([`\uFEFF${csv}`], { type: "text/csv;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const link = document.createElement("a");
    link.href = url;
    link.download = `xuewei-events-page${page}.csv`;
    link.click();
    URL.revokeObjectURL(url);
  };

  return (
    <div className="flex flex-col gap-8">
      <header>
        <h1 className="text-page-title font-bold tracking-[-0.4px] text-ink">事件浏览</h1>
        <p className="mt-1.5 text-[14px] text-pencil">
          埋点原始数据 · 共 {events.data?.meta.total ?? 0} 条
        </p>
      </header>

      <Card>
        <CardHeader
          extra={
            <div className="flex items-center gap-2">
              <Input
                value={name}
                onChange={(e) => {
                  setName(e.target.value);
                  setPage(1);
                }}
                placeholder="搜索事件名"
                icon={<Icon icon={Search} size="sm" />}
                className="w-[180px]"
              />
              <Input
                value={userId}
                onChange={(e) => {
                  setUserId(e.target.value);
                  setPage(1);
                }}
                placeholder="按用户 ID 筛选"
                className="w-[180px]"
              />
              <Button
                variant="secondary"
                icon={<Icon icon={Download} size="sm" />}
                onClick={handleExport}
                disabled={!events.data || events.data.items.length === 0}
              >
                导出本页
              </Button>
            </div>
          }
        >
          事件列表
        </CardHeader>

        {events.isLoading ? (
          <div className="p-6">
            <SkeletonList rows={5} />
          </div>
        ) : events.data && events.data.items.length > 0 ? (
          <>
            <div className="overflow-x-auto">
              <table className="w-full border-collapse">
                <thead>
                  <tr className="border-b border-line bg-table-head">
                    <th className="px-6 py-3 text-left text-[12px] font-semibold whitespace-nowrap text-pencil">
                      时间
                    </th>
                    <th className="px-6 py-3 text-left text-[12px] font-semibold whitespace-nowrap text-pencil">
                      用户
                    </th>
                    <th className="px-6 py-3 text-left text-[12px] font-semibold whitespace-nowrap text-pencil">
                      事件名
                    </th>
                    <th className="px-6 py-3 text-left text-[12px] font-semibold whitespace-nowrap text-pencil">
                      平台
                    </th>
                    <th className="px-6 py-3 text-left text-[12px] font-semibold text-pencil">
                      属性
                    </th>
                  </tr>
                </thead>
                <tbody>
                  {events.data.items.map((event) => (
                    <tr
                      key={event.id}
                      className="border-b border-line-soft transition-colors duration-(--dur-fast) ease-(--ease-in-out) last:border-b-0 hover:bg-row-hover"
                    >
                      <td className="px-6 py-3.5 text-[13px] text-ink tabular-nums">
                        {formatTimeWithSeconds(event.ts)}
                      </td>
                      <td className="px-6 py-3.5 text-[13px] text-pencil">
                        {event.user_id ? `${event.user_id.slice(0, 8)}…` : "—"}
                      </td>
                      <td className="px-6 py-3.5">
                        <Tag tone="info">{event.name}</Tag>
                      </td>
                      <td className="px-6 py-3.5 text-[13px] text-ink">{event.platform}</td>
                      <td className="px-6 py-3.5 text-[13px] text-pencil">
                        {stringifyProps(event.props)}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>

            <div className="flex items-center justify-between px-6 py-4 text-[13px] text-pencil">
              <span className="tabular-nums">
                第 {events.data.meta.page} 页 · 共 {events.data.meta.total} 条
              </span>
              <div className="flex gap-2">
                <Button
                  variant="secondary"
                  size="sm"
                  disabled={page <= 1}
                  onClick={() => setPage((p) => Math.max(1, p - 1))}
                >
                  上一页
                </Button>
                <Button
                  variant="secondary"
                  size="sm"
                  disabled={page * events.data.meta.page_size >= events.data.meta.total}
                  onClick={() => setPage((p) => p + 1)}
                >
                  下一页
                </Button>
              </div>
            </div>
          </>
        ) : (
          <EmptyState
            icon={<Icon icon={Activity} size="lg" />}
            title="没有匹配的事件"
            description="换个事件名或清空筛选条件。"
          />
        )}
      </Card>
    </div>
  );
}

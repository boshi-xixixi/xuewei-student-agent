import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { request } from "@xuewei/api-client";
import {
  Button,
  Card,
  CardHeader,
  EmptyState,
  Icon,
  Input,
  SkeletonList,
  Switch,
  Tag,
} from "@xuewei/ui";
import { FlaskConical, Users } from "lucide-react";
import { useEffect, useState } from "react";
import { toast } from "sonner";
import { formatDateTime } from "../lib/format";

const DEFAULT_EXPERIMENT_KEY = "web_home_bento";

/** 仅用于展示的内置实验文案；实际分组顺序始终以接口返回的 variants 为准。 */
const VARIANT_COPY: Record<string, Record<string, { code: string; name: string }>> = {
  web_home_bento: {
    a: { code: "A", name: "纸感流式" },
    b: { code: "B", name: "Bento" },
  },
  mobile_home_bento: {
    a: { code: "A", name: "纸感流式" },
    b: { code: "B", name: "Bento" },
    b_marker: { code: "B+马克笔", name: "Bento + 马克笔强调" },
  },
};

function variantCopy(experimentKey: string, variant: string) {
  return (
    VARIANT_COPY[experimentKey]?.[variant] ?? {
      code: variant,
      name: "未知分组",
    }
  );
}

/** 转化率展示；没有曝光时不显示 0%，避免把“无样本”误读成“效果为 0”。 */
function formatRate(rate: number | null | undefined): string {
  return rate === null || rate === undefined ? "暂无曝光" : `${(rate * 100).toFixed(1)}%`;
}

/** 实验管理与轻量指标页；只展示真实事件聚合，不生成优胜结论。 */
export function ExperimentsPage() {
  const queryClient = useQueryClient();
  const [selectedKey, setSelectedKey] = useState(DEFAULT_EXPERIMENT_KEY);
  const [days, setDays] = useState<1 | 7 | 30>(7);
  const [traffic, setTraffic] = useState("0");

  const experiments = useQuery({
    queryKey: ["admin", "experiments"],
    queryFn: () => request("get", "/api/admin/experiments"),
  });
  const experiment = experiments.data?.find((item) => item.key === selectedKey);

  const stats = useQuery({
    queryKey: ["admin", "experiment-stats", selectedKey, days],
    queryFn: () =>
      request("get", "/api/admin/experiments/{experiment_key}/stats", {
        path: { experiment_key: selectedKey },
        query: { days },
      }),
    enabled: Boolean(selectedKey),
  });

  useEffect(() => {
    if (experiment) setTraffic(String(experiment.traffic_percent));
  }, [experiment]);

  const update = useMutation({
    mutationFn: (body: { enabled?: boolean; traffic_percent?: number }) =>
      request("patch", "/api/admin/experiments/{experiment_key}", {
        path: { experiment_key: selectedKey },
        body,
      }),
    onSuccess: async () => {
      await queryClient.invalidateQueries({ queryKey: ["admin", "experiments"] });
      toast.success("实验配置已保存");
    },
    onError: (error) => toast.error(error instanceof Error ? error.message : "保存失败"),
  });

  const trafficNumber = Number(traffic);
  const trafficValid =
    Number.isInteger(trafficNumber) && trafficNumber >= 0 && trafficNumber <= 100;

  return (
    <div className="flex flex-col gap-8">
      <header>
        <h1 className="text-page-title font-bold tracking-[-0.4px] text-ink">实验</h1>
        <p className="mt-1.5 text-[14px] text-pencil">
          管理 Web 与移动端首页实验；同一账号在各实验内独立稳定分组，手动预览不计入自动实验。
        </p>
      </header>

      {experiments.isLoading ? <SkeletonList rows={4} /> : null}
      {experiments.isError ? (
        <Card className="p-6 text-[13px] text-redpen">实验配置加载失败，请稍后重试。</Card>
      ) : null}
      {experiments.data?.length === 0 ? (
        <EmptyState icon={<Icon icon={FlaskConical} size="lg" />} title="暂无实验" />
      ) : null}

      {experiments.data && experiments.data.length > 0 ? (
        <label className="flex items-center gap-3 text-[13px] font-medium text-ink">
          选择实验
          <select
            value={experiment?.key ?? selectedKey}
            onChange={(event) => setSelectedKey(event.target.value)}
            aria-label="选择实验"
            className="h-10 min-w-[260px] rounded-btn border border-line-strong bg-surface px-3 text-[13px] text-ink focus:border-pen focus:outline-none"
          >
            {experiments.data.map((item) => (
              <option key={item.key} value={item.key}>
                {item.name}（{item.key}）
              </option>
            ))}
          </select>
        </label>
      ) : null}

      {experiment ? (
        <>
          <Card>
            <CardHeader
              extra={
                <Tag tone={experiment.enabled ? "info" : "muted"}>
                  {experiment.enabled ? "运行中" : "已停止"}
                </Tag>
              }
            >
              {experiment.name}
            </CardHeader>
            <div className="flex flex-col gap-5 p-6">
              <p className="max-w-3xl text-[13px] leading-[1.8] text-pencil">
                {experiment.description}
              </p>
              <div className="flex flex-wrap items-center gap-6">
                <div className="flex items-center gap-3 text-[13px] font-medium text-ink">
                  <Switch
                    checked={experiment.enabled}
                    disabled={update.isPending}
                    onChange={(enabled) => {
                      if (enabled && experiment.traffic_percent === 0) {
                        toast.error("请先设置大于 0 的流量，再启用实验");
                        return;
                      }
                      update.mutate({ enabled });
                    }}
                    label={`启用 ${experiment.name}`}
                  />
                  <span>启用自动分流</span>
                </div>
                <label
                  htmlFor="experiment-traffic"
                  className="flex items-center gap-2 text-[13px] text-pencil"
                >
                  未分组账号流量
                  <Input
                    id="experiment-traffic"
                    type="number"
                    min={0}
                    max={100}
                    value={traffic}
                    onChange={(event) => setTraffic(event.target.value)}
                    className="h-9 w-24"
                  />
                  %
                </label>
                <Button
                  size="sm"
                  variant="secondary"
                  disabled={
                    !trafficValid ||
                    update.isPending ||
                    (experiment.enabled && trafficNumber === 0) ||
                    trafficNumber === experiment.traffic_percent
                  }
                  onClick={() => update.mutate({ traffic_percent: trafficNumber })}
                >
                  保存流量
                </Button>
                <span className="text-[12px] text-pencil">
                  更新于 {formatDateTime(experiment.updated_at)}
                </span>
              </div>
              {experiment.traffic_percent === 0 ? (
                <p role="status" className="text-[12px] text-pencil">
                  当前流量为 0；请先保存 1–100% 的比例，再启用自动分流。
                </p>
              ) : null}
              {experiment.enabled && trafficNumber === 0 ? (
                <p role="status" className="text-[12px] text-pencil">
                  运行中不能直接归零；请先停止实验，再保存 0%。
                </p>
              ) : null}
              <p className="text-[12px] leading-relaxed text-pencil">
                流量按用户 ID
                稳定计算；未命中流量的账号不锁定分组，扩大比例后仍可进入实验，已分组用户保持原变体。停止后自动流量回退
                A，手动预览仍可用。
              </p>
            </div>
          </Card>

          <Card>
            <CardHeader
              extra={
                <div className="flex rounded-btn border border-line p-0.5">
                  {([1, 7, 30] as const).map((value) => (
                    <button
                      key={value}
                      type="button"
                      onClick={() => setDays(value)}
                      className={`h-8 rounded px-3 text-[12px] ${days === value ? "bg-pen-soft font-semibold text-pen" : "text-pencil"}`}
                    >
                      近 {value} 天
                    </button>
                  ))}
                </div>
              }
            >
              分组表现
            </CardHeader>
            {stats.isLoading ? (
              <div className="p-6">
                <SkeletonList rows={3} />
              </div>
            ) : stats.data ? (
              <>
                <div className="overflow-x-auto">
                  <table className="w-full min-w-[720px] border-collapse">
                    <thead>
                      <tr className="border-b border-line bg-table-head text-left text-[12px] text-pencil">
                        <th className="px-6 py-3 font-semibold">分组</th>
                        <th className="px-6 py-3 font-semibold">累计自动分组</th>
                        <th className="px-6 py-3 font-semibold">近 {days} 日曝光用户</th>
                        <th className="px-6 py-3 font-semibold">转化用户</th>
                        <th className="px-6 py-3 font-semibold">曝光→转化</th>
                      </tr>
                    </thead>
                    <tbody>
                      {stats.data.totals.map((row) => {
                        const copy = variantCopy(experiment.key, row.variant);
                        return (
                          <tr
                            key={row.variant}
                            className="border-b border-line-soft last:border-b-0"
                          >
                            <td className="px-6 py-4">
                              <Tag
                                tone={
                                  row.variant === "a"
                                    ? "muted"
                                    : row.variant === "b_marker"
                                      ? "warn"
                                      : "info"
                                }
                              >
                                {copy.code} · {copy.name}
                              </Tag>
                            </td>
                            <td className="px-6 py-4 text-[13px] tabular-nums text-ink">
                              {row.assigned_users}
                            </td>
                            <td className="px-6 py-4 text-[13px] tabular-nums text-ink">
                              {row.exposed_users}
                            </td>
                            <td className="px-6 py-4 text-[13px] tabular-nums text-ink">
                              {row.converted_users}
                            </td>
                            <td className="px-6 py-4 text-[13px] font-medium tabular-nums text-ink">
                              {formatRate(row.conversion_rate)}
                            </td>
                          </tr>
                        );
                      })}
                    </tbody>
                  </table>
                </div>
                <div className="flex flex-col gap-2 px-6 py-4 text-[12px] leading-relaxed text-pencil">
                  <p className="flex items-center gap-1.5">
                    <Icon icon={Users} size="sm" />
                    转化口径：完成待办、完成计划项、完成专注并保存；同一用户在窗口内去重。
                  </p>
                  <p>{stats.data.note}</p>
                  <p>当前没有置信区间、样本量门槛或次日/7 日留存，不能据此直接宣布某版胜出。</p>
                </div>
              </>
            ) : (
              <p className="p-6 text-[13px] text-pencil">统计暂时无法加载，请稍后重试。</p>
            )}
          </Card>
        </>
      ) : null}
    </div>
  );
}

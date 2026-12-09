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
  Stagger,
  StaggerItem,
  Tag,
} from "@xuewei/ui";
import { Activity, AlertTriangle, BarChart3, Hourglass, Users } from "lucide-react";
import { useMemo } from "react";
import { EChartsBox } from "../components/echarts-box";
import { formatTimeWithSeconds, stringifyProps } from "../lib/format";
import { useIsDark } from "../lib/theme";

/**
 * 概览页。
 * 第一屏指标第一位固定是「主动建议采纳率」——它是北极星指标，比 DAU 重要。
 * 异常告警必须摊在首屏，不要藏进日志。
 */
export function OverviewPage() {
  const isDark = useIsDark();

  const overview = useQuery({
    queryKey: ["admin", "overview"],
    queryFn: () => request("get", "/api/admin/overview"),
  });

  const events = useQuery({
    queryKey: ["admin", "events", "recent"],
    queryFn: () => request("get", "/api/admin/events", { query: { page: 1, page_size: 8 } }),
  });

  // 推送与采纳对比柱状图：颜色随深浅色切换，保证坐标轴文字与网格线可读
  const chartOption = useMemo(() => {
    const axisText = isDark ? "#ADA69B" : "#8A857C";
    const axisLine = isDark ? "rgba(242,239,232,0.26)" : "rgba(138,133,124,0.32)";
    const splitLine = isDark ? "rgba(242,239,232,0.10)" : "rgba(138,133,124,0.14)";

    return {
      grid: { left: 0, right: 0, top: 16, bottom: 24 },
      tooltip: { trigger: "axis" },
      xAxis: {
        type: "category",
        data: ["推送", "采纳"],
        axisLine: { lineStyle: { color: axisLine } },
        axisLabel: { color: axisText, fontSize: 12 },
      },
      yAxis: {
        type: "value",
        minInterval: 1,
        splitLine: { lineStyle: { color: splitLine } },
        axisLabel: { color: axisText, fontSize: 12 },
      },
      series: [
        {
          type: "bar",
          barMaxWidth: 44,
          data: [
            {
              value: overview.data?.notify_receive ?? 0,
              itemStyle: { color: isDark ? "#93ABFF" : "#2F5BEA" },
            },
            { value: overview.data?.notify_action ?? 0, itemStyle: { color: "#FFE27A" } },
          ],
        },
      ],
    };
  }, [isDark, overview.data?.notify_receive, overview.data?.notify_action]);

  if (overview.isLoading) return <SkeletonList rows={6} />;

  if (overview.isError || !overview.data) {
    return (
      <EmptyState
        icon={<Icon icon={BarChart3} size="lg" />}
        title="概览加载失败"
        description={overview.error instanceof Error ? overview.error.message : "请刷新重试"}
      />
    );
  }

  const data = overview.data;

  return (
    <div className="flex flex-col gap-8">
      <header>
        <h1 className="text-page-title font-bold tracking-[-0.4px] text-ink">概览</h1>
        <p className="mt-1.5 text-[14px] text-pencil">
          采纳率 = 近 7 天已采纳通知数 ÷ 近 7 天创建且未过滤的通知数
        </p>
      </header>

      {/* 指标卡：第一位是北极星指标，用荧光笔强调 */}
      <div className="grid grid-cols-1 gap-4 min-[420px]:grid-cols-2 xl:grid-cols-4">
        <MetricCard
          index={0}
          highlight
          icon={<Icon icon={BarChart3} size="sm" />}
          label="主动建议采纳率"
          value={Math.round(data.adoption_rate * 100)}
          suffix="%"
          hint={`${data.notify_action} / ${data.notify_receive} 条`}
        />
        <MetricCard
          index={1}
          icon={<Icon icon={Users} size="sm" />}
          label="今日活跃"
          value={data.active_users_today}
          hint={`7 日活跃 ${data.active_users_7d}`}
        />
        <MetricCard
          index={2}
          icon={<Icon icon={Hourglass} size="sm" />}
          label="今日转写分钟"
          value={Math.round(data.recording_minutes_today)}
          hint={`配额耗尽 ${data.quota_exhausted_users} 人`}
          trend={data.quota_exhausted_users > 0 ? "down" : "flat"}
        />
        <MetricCard
          index={3}
          icon={<Icon icon={Activity} size="sm" />}
          label="未处理反馈"
          value={data.open_feedback}
          hint={data.open_feedback > 0 ? "需要处理" : "已清空"}
          trend={data.open_feedback > 0 ? "down" : "up"}
        />
      </div>

      <Card>
        <CardHeader>主动推送与采纳</CardHeader>
        <CardBody>
          <EChartsBox option={chartOption} height={200} />
          <p className="mt-3 text-[13px] text-pencil">
            琥珀色为已采纳 · 这是产品行为指标，不是厂商推送送达率
          </p>
        </CardBody>
      </Card>

      {/* 1.7 : 1 两栏：事件流 + 异常告警 */}
      <div className="grid grid-cols-1 gap-4 xl:grid-cols-[1.7fr_1fr]">
        <Card>
          <CardHeader icon={<Icon icon={Activity} size="sm" />}>最近事件流</CardHeader>
          <CardBody className="flex flex-col gap-0 p-0">
            {events.isLoading ? (
              <div className="p-6">
                <SkeletonList rows={4} />
              </div>
            ) : events.data && events.data.items.length > 0 ? (
              <Stagger>
                {events.data.items.map((event) => (
                  <StaggerItem
                    key={event.id}
                    className="border-b border-line-soft px-6 py-3.5 last:border-b-0"
                  >
                    <div className="mb-1 text-[12px] text-pencil tabular-nums">
                      {formatTimeWithSeconds(event.ts)} · {event.platform}
                    </div>
                    <div className="flex flex-wrap items-center gap-2 text-[14px] text-ink">
                      <Tag tone="info">{event.name}</Tag>
                      <span className="text-[13px] text-pencil">{stringifyProps(event.props)}</span>
                    </div>
                  </StaggerItem>
                ))}
              </Stagger>
            ) : (
              <div className="p-6 text-[13px] text-pencil">暂无事件。</div>
            )}
          </CardBody>
        </Card>

        <Card>
          <CardHeader icon={<Icon icon={AlertTriangle} size="sm" />}>异常告警</CardHeader>
          <CardBody className="flex flex-col gap-3 p-0">
            {data.anomalies.length === 0 ? (
              <p className="px-6 py-5 text-[13px] text-pencil">当前没有异常。</p>
            ) : (
              data.anomalies.map((anomaly, index) => (
                // 异常项是自由结构对象，没有稳定 id，且只读不重排
                // biome-ignore lint/suspicious/noArrayIndexKey: 后端未提供稳定 id
                <div key={index} className="border-b border-line-soft px-6 py-3.5 last:border-b-0">
                  {/* 异常结构由后端自由返回，这里如实展示键值，不猜测字段含义 */}
                  <div className="flex flex-wrap items-center gap-2">
                    {Object.entries(anomaly).map(([key, value]) => (
                      <Tag key={key} tone={key === "severity" ? "danger" : "muted"}>
                        {key}: {typeof value === "object" ? JSON.stringify(value) : String(value)}
                      </Tag>
                    ))}
                  </div>
                </div>
              ))
            )}
          </CardBody>
        </Card>
      </div>
    </div>
  );
}

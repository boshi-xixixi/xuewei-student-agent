import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ApiError, request, type Schemas } from "@xuewei/api-client";
import {
  Button,
  Card,
  CardHeader,
  EmptyState,
  Icon,
  Input,
  MetricCard,
  SkeletonList,
} from "@xuewei/ui";
import { Hourglass } from "lucide-react";
import { useState } from "react";
import { toast } from "sonner";
import { daysAgoDate, secondsToMinutes, todayDate } from "../lib/format";

/**
 * 配额与用量页。
 * 上面是区间用量与成本汇总，下面是逐人配额设置。
 * 成本估算只有在后端配置了单价并写入估算后才有值，为 0 不代表实际免费。
 */
export function UsagePage() {
  const [startDate, setStartDate] = useState(daysAgoDate(7));
  const [endDate, setEndDate] = useState(todayDate());

  const usage = useQuery({
    queryKey: ["admin", "usage", startDate, endDate],
    queryFn: () =>
      request("get", "/api/admin/usage", {
        query: { start_date: startDate, end_date: endDate },
      }),
  });

  const users = useQuery({
    queryKey: ["admin", "users", "quota"],
    queryFn: () => request("get", "/api/admin/users", { query: { page: 1, page_size: 50 } }),
  });

  return (
    <div className="flex flex-col gap-8">
      <header className="flex items-end justify-between">
        <div>
          <h1 className="text-page-title font-bold tracking-[-0.4px] text-ink">配额与用量</h1>
          <p className="mt-1.5 text-[14px] text-pencil">
            成本估算依赖后端配置的单价，为 0 不代表实际免费
          </p>
        </div>
        <div className="flex items-end gap-2">
          <label htmlFor="usage-start" className="flex flex-col gap-1">
            <span className="text-[12px] text-pencil">开始日期</span>
            <Input
              id="usage-start"
              type="date"
              value={startDate}
              onChange={(e) => setStartDate(e.target.value)}
              className="w-[150px] tabular-nums"
            />
          </label>
          <label htmlFor="usage-end" className="flex flex-col gap-1">
            <span className="text-[12px] text-pencil">结束日期</span>
            <Input
              id="usage-end"
              type="date"
              value={endDate}
              onChange={(e) => setEndDate(e.target.value)}
              className="w-[150px] tabular-nums"
            />
          </label>
        </div>
      </header>

      {usage.isLoading ? (
        <SkeletonList rows={3} />
      ) : usage.isError || !usage.data ? (
        <EmptyState
          icon={<Icon icon={Hourglass} size="lg" />}
          title="用量加载失败"
          description={usage.error instanceof Error ? usage.error.message : "请刷新重试"}
        />
      ) : (
        <div className="grid grid-cols-3 gap-4">
          <MetricCard
            index={0}
            icon={<Icon icon={Hourglass} size="sm" />}
            label="实时转写"
            value={secondsToMinutes(usage.data.realtime_seconds)}
            decimals={1}
            suffix=" 分钟"
            hint={`课后转写 ${secondsToMinutes(usage.data.batch_seconds)} 分钟`}
          />
          <MetricCard
            index={1}
            label="LLM Token"
            value={usage.data.llm_input_tokens + usage.data.llm_output_tokens}
            hint={`输入 ${usage.data.llm_input_tokens} · 输出 ${usage.data.llm_output_tokens}`}
          />
          <MetricCard
            index={2}
            label="成本估算"
            value={usage.data.asr_cost_estimate + usage.data.llm_cost_estimate}
            decimals={2}
            suffix=" 元"
            hint={`ASR ${usage.data.asr_cost_estimate.toFixed(2)} · LLM ${usage.data.llm_cost_estimate.toFixed(2)}`}
          />
        </div>
      )}

      <Card>
        <CardHeader>配额设置</CardHeader>
        {users.isLoading ? (
          <div className="p-6">
            <SkeletonList rows={4} />
          </div>
        ) : users.data && users.data.items.length > 0 ? (
          <div className="overflow-x-auto">
            <table className="w-full border-collapse">
              <thead>
                <tr className="border-b border-line bg-table-head">
                  <th className="px-6 py-3 text-left text-[12px] font-semibold text-pencil">
                    邮箱
                  </th>
                  <th className="px-6 py-3 text-left text-[12px] font-semibold text-pencil">
                    每日转写分钟
                  </th>
                  <th className="px-6 py-3 text-left text-[12px] font-semibold text-pencil">
                    每日推送上限
                  </th>
                  <th className="px-6 py-3 text-right text-[12px] font-semibold text-pencil">
                    操作
                  </th>
                </tr>
              </thead>
              <tbody>
                {users.data.items.map((user) => (
                  <QuotaRow key={user.id} user={user} />
                ))}
              </tbody>
            </table>
          </div>
        ) : (
          <EmptyState title="没有用户" description="先在用户页发号。" />
        )}
      </Card>
    </div>
  );
}

/**
 * 配额设置行。改完点保存才发请求，避免每敲一个数字就打一次接口。
 */
function QuotaRow({ user }: { user: Schemas["AdminUserListItem"] }) {
  const queryClient = useQueryClient();
  const [minutes, setMinutes] = useState(String(user.daily_recording_minutes ?? 0));
  const [pushLimit, setPushLimit] = useState(String(user.daily_push_limit ?? 0));

  const save = useMutation({
    mutationFn: () =>
      request("patch", "/api/admin/users/{user_id}", {
        path: { user_id: user.id },
        body: {
          daily_recording_minutes: Number(minutes) || 0,
          daily_push_limit: Number(pushLimit) || 0,
        },
      }),
    onSuccess: () => {
      toast.success(`${user.email} 配额已保存`);
      void queryClient.invalidateQueries({ queryKey: ["admin", "users"] });
    },
    onError: (error) => {
      toast.error(error instanceof ApiError ? error.message : "保存失败");
    },
  });

  const dirty =
    Number(minutes) !== (user.daily_recording_minutes ?? 0) ||
    Number(pushLimit) !== (user.daily_push_limit ?? 0);

  return (
    <tr className="border-b border-line-soft transition-colors duration-(--dur-fast) ease-(--ease-in-out) last:border-b-0 hover:bg-row-hover">
      <td className="px-6 py-3.5 text-[14px] text-ink">{user.email}</td>
      <td className="px-6 py-3.5">
        <Input
          type="number"
          min={0}
          value={minutes}
          onChange={(e) => setMinutes(e.target.value)}
          className="w-[100px] tabular-nums"
          aria-label={`${user.email} 每日转写分钟`}
        />
      </td>
      <td className="px-6 py-3.5">
        <Input
          type="number"
          min={0}
          value={pushLimit}
          onChange={(e) => setPushLimit(e.target.value)}
          className="w-[100px] tabular-nums"
          aria-label={`${user.email} 每日推送上限`}
        />
      </td>
      <td className="px-6 py-3.5 text-right">
        <Button
          variant="secondary"
          size="sm"
          disabled={!dirty || save.isPending}
          onClick={() => save.mutate()}
        >
          {save.isPending ? "保存中…" : "保存"}
        </Button>
      </td>
    </tr>
  );
}

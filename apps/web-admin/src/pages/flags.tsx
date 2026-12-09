import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ApiError, request, type Schemas } from "@xuewei/api-client";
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
import { SlidersHorizontal, Wrench } from "lucide-react";
import { useEffect, useState } from "react";
import { toast } from "sonner";
import { formatDateTime } from "../lib/format";

/**
 * 全局开关页：出故障时的止血阀。
 * 开关列表与描述全部来自后端，前端不硬编码开关项，新增开关无需改前端。
 */
export function FlagsPage() {
  const flags = useQuery({
    queryKey: ["admin", "flags"],
    queryFn: () => request("get", "/api/admin/flags"),
  });

  return (
    <div className="flex flex-col gap-8">
      <header>
        <h1 className="text-page-title font-bold tracking-[-0.4px] text-ink">全局开关</h1>
        <p className="mt-1.5 text-[14px] text-pencil">
          出故障时的止血阀。关闭后相关能力立即对所有客户端生效。
        </p>
      </header>

      <MaintenanceCard />

      {flags.isLoading ? (
        <SkeletonList rows={5} />
      ) : flags.data && flags.data.length > 0 ? (
        <Card>
          {flags.data.map((flag) => (
            <FlagRow key={flag.key} flag={flag} />
          ))}
        </Card>
      ) : (
        <Card>
          <EmptyState
            icon={<Icon icon={SlidersHorizontal} size="lg" />}
            title="没有开关"
            description="后端未返回任何全局开关。"
          />
        </Card>
      )}
    </div>
  );
}

/** 维护控制：开启前要求输入确认词，避免误触导致学生业务中断。 */
function MaintenanceCard() {
  const queryClient = useQueryClient();
  const [message, setMessage] = useState("");
  const [confirmText, setConfirmText] = useState("");
  const [confirming, setConfirming] = useState(false);

  const maintenance = useQuery({
    queryKey: ["admin", "maintenance"],
    queryFn: () => request("get", "/api/admin/maintenance"),
  });

  useEffect(() => {
    if (maintenance.data) setMessage(maintenance.data.message);
  }, [maintenance.data]);

  const update = useMutation({
    mutationFn: (enabled: boolean) =>
      request("put", "/api/admin/maintenance", { body: { enabled, message: message.trim() } }),
    onSuccess: async (data) => {
      queryClient.setQueryData(["admin", "maintenance"], data);
      await queryClient.invalidateQueries({ queryKey: ["admin", "flags"] });
      toast.success(
        data.enabled ? "维护模式已开启，学生业务请求将被暂停" : "维护模式已关闭，学生端恢复访问",
      );
      setConfirming(false);
      setConfirmText("");
    },
    onError: (error) => toast.error(error instanceof Error ? error.message : "维护状态保存失败"),
  });

  const enabled = maintenance.data?.enabled ?? false;
  const canSave = message.trim().length > 0 && message.trim().length <= 500;

  return (
    <Card className={enabled ? "border-redpen/50" : undefined}>
      <CardHeader
        icon={<Icon icon={Wrench} size="sm" />}
        extra={<Tag tone={enabled ? "danger" : "muted"}>{enabled ? "维护中" : "正常开放"}</Tag>}
      >
        维护模式
      </CardHeader>
      <div className="flex flex-col gap-4 p-6">
        <p className="max-w-3xl text-[13px] leading-[1.8] text-pencil">
          开启后，普通学生的课程、待办、问答等业务接口会返回
          503，学生端显示维护页；管理员、健康检查、登录、刷新和退出保持可用。已保存数据不会被删除。
        </p>
        <label htmlFor="maintenance-message" className="text-[13px] font-medium text-ink">
          学生可见公告
          <Input
            id="maintenance-message"
            value={message}
            maxLength={500}
            onChange={(event) => setMessage(event.target.value)}
            disabled={update.isPending}
            className="mt-2"
            placeholder="说明正在维护什么、预计何时恢复"
          />
        </label>
        <div className="flex flex-wrap items-center gap-3">
          <Button
            variant={enabled ? "primary" : "secondary"}
            disabled={update.isPending || !canSave}
            onClick={() => {
              if (enabled) update.mutate(false);
              else setConfirming(true);
            }}
          >
            {enabled ? "关闭维护并恢复访问" : "开启维护模式"}
          </Button>
          <Button
            variant="ghost"
            disabled={update.isPending || !canSave || message === maintenance.data?.message}
            onClick={() => update.mutate(enabled)}
          >
            仅保存公告
          </Button>
          {maintenance.data?.updated_at ? (
            <span className="text-[12px] text-pencil">
              更新于 {formatDateTime(maintenance.data.updated_at)}
            </span>
          ) : null}
        </div>

        {confirming ? (
          <div className="flex flex-col gap-3 rounded-btn border border-redpen/35 bg-paper p-4">
            <p className="text-[13px] leading-relaxed text-redpen">
              这会立即暂停普通学生的业务请求。请在下方输入「开启维护」后确认。
            </p>
            <Input
              aria-label="输入开启维护确认词"
              value={confirmText}
              onChange={(event) => setConfirmText(event.target.value)}
              placeholder="开启维护"
              className="max-w-xs"
            />
            <div className="flex gap-2">
              <Button
                size="sm"
                disabled={confirmText.trim() !== "开启维护" || update.isPending}
                onClick={() => update.mutate(true)}
              >
                确认开启
              </Button>
              <Button
                size="sm"
                variant="ghost"
                onClick={() => {
                  setConfirming(false);
                  setConfirmText("");
                }}
              >
                取消
              </Button>
            </div>
          </div>
        ) : null}
      </div>
    </Card>
  );
}

/**
 * 单个开关行。切换后立即写接口，失败时回滚到服务端返回值。
 */
function FlagRow({ flag }: { flag: Schemas["FlagOut"] }) {
  const queryClient = useQueryClient();

  const update = useMutation({
    mutationFn: (enabled: boolean) =>
      request("patch", "/api/admin/flags/{key}", {
        path: { key: flag.key },
        body: { enabled },
      }),
    onSuccess: (updated) => {
      toast.success(`${flag.key} 已${updated.enabled ? "开启" : "关闭"}`);
      void queryClient.invalidateQueries({ queryKey: ["admin", "flags"] });
    },
    onError: (error) => {
      toast.error(error instanceof ApiError ? error.message : "切换失败");
      void queryClient.invalidateQueries({ queryKey: ["admin", "flags"] });
    },
  });

  return (
    <div className="flex items-center gap-4 border-b border-line-soft px-6 py-4 last:border-b-0">
      <div className="w-[300px] shrink-0">
        <div className="text-[14px] font-medium text-ink">{flag.key}</div>
        <div className="mt-0.5 text-[12px] text-pencil tabular-nums">
          更新于 {formatDateTime(flag.updated_at)}
        </div>
      </div>
      <div className="flex-1 text-[13px] text-pencil">{flag.description ?? "—"}</div>
      <Switch
        checked={flag.enabled}
        onChange={(next) => update.mutate(next)}
        label={`${flag.key} 开关`}
        disabled={update.isPending}
      />
    </div>
  );
}

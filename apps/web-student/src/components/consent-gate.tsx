import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Link } from "@tanstack/react-router";
import { ApiError, request, tokenStore } from "@xuewei/api-client";
import { Button, Card, CardBody, Icon } from "@xuewei/ui";
import { Check, LoaderCircle, ShieldCheck } from "lucide-react";
import { useState } from "react";
import { useLogout } from "../lib/auth";

/** 当前协议状态查询 key，确认成功后直接更新缓存。 */
export const LEGAL_STATUS_QUERY_KEY = ["users", "me", "legal-status"] as const;

/** 年龄声明选项；不收集出生日期或身份证号码。 */
type AgeGroup = "adult" | "minor_14_17" | "under_14";

/**
 * 首次登录协议确认闸门。
 * 已确认用户不渲染任何内容；加载失败时允许重试和退出，不会无限白屏。
 */
export function ConsentGate() {
  const queryClient = useQueryClient();
  const logout = useLogout();
  const status = useQuery({
    queryKey: LEGAL_STATUS_QUERY_KEY,
    queryFn: () => request("get", "/api/v1/users/me/legal-status"),
    enabled: tokenStore.isAuthenticated,
    retry: 1,
  });
  const [accepted, setAccepted] = useState(false);
  const [ageGroup, setAgeGroup] = useState<AgeGroup>("adult");
  const [guardianConfirmed, setGuardianConfirmed] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const confirm = useMutation({
    mutationFn: () => {
      const required = status.data?.required_versions;
      if (!required?.terms || !required.privacy) {
        throw new Error("协议版本尚未加载");
      }
      return request("post", "/api/v1/users/me/consents", {
        body: {
          terms_version: required.terms,
          privacy_version: required.privacy,
          age_group: ageGroup,
          guardian_confirmed: ageGroup === "under_14" && guardianConfirmed,
          platform: "web-student",
        },
      });
    },
    onSuccess: (data) => {
      queryClient.setQueryData(LEGAL_STATUS_QUERY_KEY, data);
    },
    onError: (reason) => {
      setError(reason instanceof ApiError ? reason.message : "确认失败，请稍后重试");
    },
  });

  if (!tokenStore.isAuthenticated) return null;
  if (status.isLoading) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-paper text-pencil">
        <Icon icon={LoaderCircle} className="animate-spin" size="md" />
        <span className="ml-2 text-[13px]">正在检查协议确认状态…</span>
      </div>
    );
  }
  if (status.isError) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-paper px-5">
        <Card className="w-full max-w-md">
          <CardBody className="flex flex-col gap-4">
            <h1 className="text-[20px] font-bold text-ink">暂时无法检查协议状态</h1>
            <p className="text-[13px] leading-[1.7] text-pencil">
              请检查网络后重试。你也可以退出登录，稍后再试。
            </p>
            <div className="flex justify-end gap-2">
              <Button type="button" size="sm" variant="ghost" onClick={() => logout.mutate()}>
                退出登录
              </Button>
              <Button
                type="button"
                size="sm"
                variant="secondary"
                onClick={() => void status.refetch()}
              >
                重新检查
              </Button>
            </div>
          </CardBody>
        </Card>
      </div>
    );
  }
  if (!status.data?.needs_acceptance) return null;

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center overflow-y-auto bg-ink/35 p-4 backdrop-blur-[2px]">
      <Card className="my-auto w-full max-w-lg">
        <CardBody className="flex flex-col gap-5">
          <div className="flex items-start gap-3">
            <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-btn bg-amber-soft text-ink">
              <Icon icon={ShieldCheck} size="md" />
            </span>
            <div>
              <h1 className="text-[22px] font-semibold tracking-[-0.035em] text-ink">
                使用前，请确认隐私与录音规则
              </h1>
              <p className="mt-1.5 text-[12px] leading-[1.7] text-pencil">
                我们会处理课表、待办、通知截图、课件、录音和学习行为数据。请阅读完整文本，确认后再使用。
              </p>
            </div>
          </div>

          <div className="flex flex-col gap-2 rounded-btn border border-line bg-paper p-3 text-[12px] leading-[1.7]">
            <Link
              to="/legal/terms"
              target="_blank"
              className="font-medium text-pen hover:underline"
            >
              《用户服务协议》
            </Link>
            <Link
              to="/legal/privacy"
              target="_blank"
              className="font-medium text-pen hover:underline"
            >
              《隐私政策》
            </Link>
            <span className="text-pencil">新窗口打开；版本以页面底部显示为准。</span>
          </div>

          <fieldset className="flex flex-col gap-2">
            <legend className="mb-1 text-[12px] font-medium text-ink">你的年龄段</legend>
            {(
              [
                ["adult", "已满 18 周岁"],
                ["minor_14_17", "14–17 周岁"],
                ["under_14", "未满 14 周岁"],
              ] as const
            ).map(([value, label]) => (
              <label key={value} className="flex items-center gap-2 text-[13px] text-ink-soft">
                <input
                  type="radio"
                  name="age-group"
                  value={value}
                  checked={ageGroup === value}
                  onChange={() => setAgeGroup(value)}
                  className="h-4 w-4 accent-[#2F5BEA]"
                />
                {label}
              </label>
            ))}
          </fieldset>

          {ageGroup === "under_14" ? (
            <label className="flex items-start gap-2.5 rounded-btn bg-amber-soft/60 p-3 text-[12px] leading-[1.7] text-ink">
              <input
                type="checkbox"
                checked={guardianConfirmed}
                onChange={(event) => setGuardianConfirmed(event.target.checked)}
                className="mt-0.5 h-4 w-4 accent-[#2F5BEA]"
              />
              我是未成年人的监护人，已阅读并同意《用户服务协议》和《隐私政策》，同意其在监护人指导下使用。
            </label>
          ) : null}

          <label className="flex items-start gap-2.5 text-[12px] leading-[1.7] text-ink-soft">
            <input
              type="checkbox"
              checked={accepted}
              onChange={(event) => setAccepted(event.target.checked)}
              className="mt-0.5 h-4 w-4 accent-[#2F5BEA]"
            />
            我已阅读并同意上述协议，理解录音、截图和课件可能包含他人个人信息，并会在取得必要许可后上传。
          </label>

          {error ? (
            <p role="alert" className="text-[12px] leading-[1.6] text-redpen">
              {error}
            </p>
          ) : null}

          <div className="flex items-center justify-between gap-3">
            <Button type="button" size="sm" variant="ghost" onClick={() => logout.mutate()}>
              退出登录
            </Button>
            <Button
              type="button"
              size="md"
              disabled={!accepted || confirm.isPending}
              onClick={() => {
                setError(null);
                if (!accepted) {
                  setError("请先阅读并勾选同意用户协议和隐私政策");
                  return;
                }
                if (ageGroup === "under_14" && !guardianConfirmed) {
                  setError("未满 14 周岁须由监护人阅读并确认同意");
                  return;
                }
                confirm.mutate();
              }}
              icon={<Icon icon={confirm.isPending ? LoaderCircle : Check} size="sm" />}
            >
              {confirm.isPending ? "正在保存…" : "同意并继续"}
            </Button>
          </div>
        </CardBody>
      </Card>
    </div>
  );
}

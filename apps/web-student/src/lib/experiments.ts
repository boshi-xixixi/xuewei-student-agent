import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { request } from "@xuewei/api-client";
import { useEffect, useRef } from "react";

/** 当前 Web 首页实验的固定 key，与后端和事件属性保持一致。 */
export const WEB_HOME_EXPERIMENT_KEY = "web_home_bento";

/** 实验配置查询键。 */
export const experimentKeys = {
  webHome: () => ["experiments", "web-home"] as const,
};

/** 读取当前账号的稳定分组；接口失败时保留 A 版，不阻塞今日数据。 */
export function useWebHomeExperiment() {
  return useQuery({
    queryKey: experimentKeys.webHome(),
    queryFn: () => request("get", "/api/v1/experiments/web-home"),
    staleTime: 60_000,
    retry: false,
  });
}

/** 手动选择 A/B 或清除覆盖；成功后立即更新缓存。 */
export function useChooseWebHomeVariant() {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: (variant: "a" | "b" | null) =>
      request("put", "/api/v1/experiments/web-home/choice", {
        body: { variant },
      }),
    onSuccess: (config) => {
      queryClient.setQueryData(experimentKeys.webHome(), config);
    },
  });
}

/** 上报不含正文的实验事件；同一页面会话内每个事件只发一次。 */
export function useExperimentTracking(
  config: { variant: "a" | "b"; source: "auto" | "manual" | "default" } | undefined,
) {
  const sent = useRef(new Set<string>());
  const variant = config?.variant;
  const source = config?.source;
  useEffect(() => {
    // 配置未返回时不使用默认 A 上报，避免把“尚未分流”计入实验。
    if (!variant || !source) return;
    const dedupeKey = `web_home_view:${variant}:${source}`;
    if (sent.current.has(dedupeKey)) return;
    sent.current.add(dedupeKey);
    void request("post", "/api/v1/analytics/events", {
      body: {
        events: [
          {
            name: "web_home_view",
            platform: "web-student",
            props: {
              experiment_key: WEB_HOME_EXPERIMENT_KEY,
              variant,
              source,
            },
          },
        ],
      },
    }).catch(() => {
      // 埋点失败不影响学习主流程；允许下次挂载重新尝试。
      sent.current.delete(dedupeKey);
    });
  }, [source, variant]);
}

/** 实验配置中埋点所需的最小字段。 */
type ExperimentEventConfig = {
  variant: "a" | "b";
  source: "auto" | "manual" | "default";
};

/** 为完成等待事项等转化事件附带当前实验属性，不发送任何任务标题或正文。 */
export function experimentEventProps(config: ExperimentEventConfig | undefined) {
  return config
    ? {
        experiment_key: WEB_HOME_EXPERIMENT_KEY,
        variant: config.variant,
        source: config.source,
      }
    : {};
}

/** 上报实验转化；配置未返回时不发事件，埋点失败不阻断学习操作。 */
export function trackExperimentConversion(
  config: ExperimentEventConfig | undefined,
  name: "ddl_complete" | "study_plan_item_complete" | "focus_end",
): void {
  if (!config) return;
  void request("post", "/api/v1/analytics/events", {
    body: {
      events: [
        {
          name,
          platform: "web-student",
          props: experimentEventProps(config),
        },
      ],
    },
  }).catch(() => undefined);
}

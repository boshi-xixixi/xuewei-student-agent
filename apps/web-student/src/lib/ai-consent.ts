import { ApiError, request } from "@xuewei/api-client";

/** 当前隐私政策版本；必须与后端 PRIVACY_VERSION 保持一致。 */
export const PRIVACY_VERSION = "2026.12-v1";

/**
 * 判断错误是否为 AI 处理授权缺失。
 * 历史录音和仅录音会话在转写、生成纪要时都会返回该错误码。
 */
export function isAiConsentRequired(error: unknown): boolean {
  return error instanceof ApiError && error.code === "AI_CONSENT_REQUIRED";
}

/**
 * 请求用户补充 AI 处理授权。
 * 使用浏览器确认框只是内测阶段的最小交互；正式版应替换为带协议链接的对话框。
 * 返回 false 表示用户拒绝，调用方不得继续重试 AI 处理。
 */
export async function ensureAiConsent(recordingId: string): Promise<boolean> {
  const confirmed = window.confirm(
    "该操作会把录音、转写文本或课件片段发送给 AI 服务，用于语音识别或生成课堂纪要。\n\n请确认你已取得必要许可，并同意按《隐私政策》处理；原音仍按 90 天保留策略执行。是否现在同意并继续？",
  );
  if (!confirmed) return false;
  await request("post", "/api/v1/recordings/{recording_id}/ai-consent", {
    path: { recording_id: recordingId },
    body: { confirmed: true, privacy_version: PRIVACY_VERSION },
  });
  return true;
}

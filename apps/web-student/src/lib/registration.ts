import type { Schemas } from "@xuewei/api-client";

/** 注册状态在页面中的归一化表示；未知状态一律按不可注册处理。 */
export type RegistrationAccess = "loading" | "open" | "invite_only" | "unknown";

/** 注册表单字段名，用于把错误关联到具体输入框。 */
export type RegistrationField = "email" | "displayName" | "password" | "confirmPassword";

/** 注册表单原始值或规范化后的值。 */
export interface RegistrationFormValues {
  email: string;
  displayName: string;
  password: string;
  confirmPassword: string;
}

/** 按字段保存的校验错误；没有错误时为空对象。 */
export type RegistrationFormErrors = Partial<Record<RegistrationField, string>>;

/**
 * 根据公开状态接口和查询状态决定页面展示哪种注册视图。
 * 只有 enabled=true 且 mode=open 才开放表单；其余已知或异常组合均失败关闭。
 */
export function getRegistrationAccess(
  status: Schemas["RegistrationStatusOut"] | undefined,
  query: { isPending: boolean; hasError: boolean },
): RegistrationAccess {
  // 即使保留了上一次成功缓存，最近一次状态查询失败也按未知处理并提供重试。
  if (query.hasError) return "unknown";
  if (status?.enabled === true && status.mode === "open") return "open";
  if (status?.enabled === false && status.mode === "invite_only") return "invite_only";
  if (!status && query.isPending) return "loading";
  return "unknown";
}

/**
 * 生成登录页注册区域文案，避免开放注册后仍提示只能找管理员。
 */
export function getLoginRegistrationCopy(access: RegistrationAccess): {
  description: string;
  prompt: string;
  linkLabel: string;
  showLink: boolean;
} {
  switch (access) {
    case "open":
      return {
        description: "使用邮箱和密码登录，继续今天的学习。",
        prompt: "没有账号？",
        linkLabel: "创建账号",
        showLink: true,
      };
    case "invite_only":
      return {
        description: "使用管理员发放的邮箱账号登录。",
        prompt: "当前为邀请制，账号由管理员发放。",
        linkLabel: "注册说明",
        showLink: true,
      };
    case "unknown":
      return {
        description: "使用邮箱和密码登录。",
        prompt: "暂时无法确认注册状态。",
        linkLabel: "查看注册说明",
        showLink: true,
      };
    case "loading":
      return {
        description: "使用邮箱和密码登录。",
        prompt: "正在确认注册方式…",
        linkLabel: "创建账号",
        showLink: false,
      };
  }
}

/**
 * 规范化邮箱和昵称：邮箱去空格并转小写，昵称只去掉首尾空白。
 * 密码和确认密码保持原样，避免无意改变用户输入。
 */
export function normalizeRegistrationForm(values: RegistrationFormValues): RegistrationFormValues {
  return {
    ...values,
    email: values.email.trim().toLowerCase(),
    displayName: values.displayName.trim(),
  };
}

/**
 * 校验注册表单，规则与后端保持一致。
 * 邮箱必填且格式合法；昵称可选但最多 80 字；密码 8–128 位且同时含字母和数字。
 */
export function validateRegistrationForm(values: RegistrationFormValues): RegistrationFormErrors {
  const errors: RegistrationFormErrors = {};

  if (!values.email) {
    errors.email = "请输入邮箱";
  } else if (values.email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(values.email)) {
    errors.email = "请输入有效的邮箱地址";
  }

  if (values.displayName.length > 80) {
    errors.displayName = "昵称不能超过 80 个字符";
  }

  if (!values.password) {
    errors.password = "请设置密码";
  } else if (values.password.length > 128) {
    errors.password = "密码不能超过 128 位";
  } else if (
    values.password.length < 8 ||
    !/[A-Za-z]/.test(values.password) ||
    !/\d/.test(values.password)
  ) {
    errors.password = "密码至少 8 位，并同时包含字母和数字";
  }

  if (!values.confirmPassword) {
    errors.confirmPassword = "请再次输入密码";
  } else if (values.password !== values.confirmPassword) {
    errors.confirmPassword = "两次输入的密码不一致";
  }

  return errors;
}

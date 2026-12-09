/** 主题偏好：跟随系统 / 浅色 / 深色 */
export type ThemeMode = "system" | "light" | "dark";

/** 本地存储键；只保存界面偏好，不涉及账号数据 */
const THEME_STORAGE_KEY = "xuewei.theme.mode";

/** 系统深色模式媒体查询；旧浏览器不支持时按浅色处理 */
function darkMediaQuery(): MediaQueryList | null {
  if (typeof window.matchMedia !== "function") return null;
  return window.matchMedia("(prefers-color-scheme: dark)");
}

/**
 * 读取用户主题偏好。
 * 存储不可用或值非法时返回 system，保证默认跟随系统。
 */
export function getThemeMode(): ThemeMode {
  try {
    const value = window.localStorage.getItem(THEME_STORAGE_KEY);
    if (value === "light" || value === "dark" || value === "system") return value;
  } catch {
    // 隐私模式下读取失败不影响页面，按跟随系统处理
  }
  return "system";
}

/**
 * 把偏好解析成实际主题并写到 <html data-theme>。
 * CSS 只认 light/dark，system 在这里解析，避免样式里维护三套色板。
 */
export function applyThemeMode(mode: ThemeMode): "light" | "dark" {
  const resolved = mode === "system" ? (darkMediaQuery()?.matches ? "dark" : "light") : mode;
  document.documentElement.dataset.theme = resolved;
  document.documentElement.style.colorScheme = resolved;
  return resolved;
}

/**
 * 保存并应用主题偏好。
 * 写入失败时仍对当前页面生效，下次打开再恢复系统默认。
 */
export function setThemeMode(mode: ThemeMode): void {
  try {
    window.localStorage.setItem(THEME_STORAGE_KEY, mode);
  } catch {
    // 存储已满或被浏览器禁用时，只影响持久化
  }
  applyThemeMode(mode);
}

/**
 * 初始化主题并监听系统/其他标签页变化。
 * 应在 React 渲染前调用一次；返回取消监听函数，方便测试与卸载。
 */
export function initTheme(): () => void {
  applyThemeMode(getThemeMode());
  const media = darkMediaQuery();
  const handleSystemChange = () => {
    if (getThemeMode() === "system") applyThemeMode("system");
  };
  const handleStorageChange = (event: StorageEvent) => {
    if (event.key === THEME_STORAGE_KEY) applyThemeMode(getThemeMode());
  };

  media?.addEventListener("change", handleSystemChange);
  window.addEventListener("storage", handleStorageChange);
  return () => {
    media?.removeEventListener("change", handleSystemChange);
    window.removeEventListener("storage", handleStorageChange);
  };
}

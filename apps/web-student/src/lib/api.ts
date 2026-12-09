import { configureApi } from "@xuewei/api-client";

/**
 * 初始化 API 客户端。
 * 留空表示同源（开发期走 Vite 代理，生产期前后端同域）。
 */
configureApi({
  baseUrl: import.meta.env.VITE_API_BASE_URL ?? "",
  platform: "web-student",
});

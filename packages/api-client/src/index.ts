/**
 * 学委 · API 客户端出口
 * 类型由 OpenAPI 契约生成，改后端后重新执行 pnpm gen 即可让前端在编译期发现不一致。
 */

export { type ApiClientOptions, configureApi, getApiOptions, request, upload } from "./client";
export { ApiError, parseApiError } from "./errors";
export { type TokenSet, tokenStore } from "./tokens";
export type {
  HttpMethod,
  PathParamsOf,
  QueryParamsOf,
  RequestArgs,
  RequestBodyOf,
  RequestConfig,
  ResponseOf,
  Schemas,
} from "./types";

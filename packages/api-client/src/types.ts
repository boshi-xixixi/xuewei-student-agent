import type { components, paths } from "./schema";

/** 契约里所有数据模型，业务代码直接引用，不再手写 DTO */
export type Schemas = components["schemas"];

/** 支持的 HTTP 方法 */
export type HttpMethod = "get" | "post" | "put" | "patch" | "delete";

/** 取某个路径 + 方法对应的 operation 定义 */
type Op<P extends keyof paths, M extends HttpMethod> = NonNullable<paths[P][M]>;

/** 取 operation 的 parameters 段 */
type ParamsOf<P extends keyof paths, M extends HttpMethod> =
  Op<P, M> extends {
    parameters: infer Pm;
  }
    ? Pm
    : Record<string, never>;

/** 路径参数，例如 /ddls/{ddl_id} 的 { ddl_id: string } */
export type PathParamsOf<P extends keyof paths, M extends HttpMethod> =
  ParamsOf<P, M> extends { path?: infer Pp } ? Exclude<Pp, undefined | never> : never;

/** 查询参数，没有声明时为 never，调用方就不能传 */
export type QueryParamsOf<P extends keyof paths, M extends HttpMethod> =
  ParamsOf<P, M> extends { query?: infer Q } ? Exclude<Q, undefined | never> : never;

/** JSON 请求体，没有声明时为 never，调用方就不能传 */
export type RequestBodyOf<P extends keyof paths, M extends HttpMethod> =
  Op<P, M> extends {
    requestBody: { content: { "application/json": infer B } };
  }
    ? B
    : never;

/** 200 / 201 / 202 的 JSON 响应体；204 无响应体，运行时单独返回 undefined */
export type ResponseOf<P extends keyof paths, M extends HttpMethod> =
  Op<P, M> extends {
    responses: infer R;
  }
    ? R extends { 200: { content: { "application/json": infer B } } }
      ? B
      : R extends { 201: { content: { "application/json": infer B } } }
        ? B
        : R extends { 202: { content: { "application/json": infer B } } }
          ? B
          : never
    : never;

/** 请求配置里除路径参数外的公共部分 */
interface BaseRequestConfig<P extends keyof paths, M extends HttpMethod> {
  query?: QueryParamsOf<P, M>;
  body?: RequestBodyOf<P, M>;
  signal?: AbortSignal;
}

/**
 * 单次请求的配置，字段类型完全由契约推导。
 * 路径里带 {占位符} 时 path 必填，不带时不允许传 path。
 */
export type RequestConfig<P extends keyof paths, M extends HttpMethod> = [
  PathParamsOf<P, M>,
] extends [never]
  ? BaseRequestConfig<P, M> & { path?: never }
  : BaseRequestConfig<P, M> & { path: PathParamsOf<P, M> };

/** 路径带占位符时 config 必填，否则可选 */
export type RequestArgs<P extends keyof paths, M extends HttpMethod> = [
  PathParamsOf<P, M>,
] extends [never]
  ? [config?: RequestConfig<P, M>]
  : [config: RequestConfig<P, M>];

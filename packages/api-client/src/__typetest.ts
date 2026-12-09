/**
 * 类型自检：验证契约推导是否真的生效。
 * 这个文件不参与构建，只用于 typecheck，改契约后能立刻发现推导失效。
 */
import { request } from "./client";
import type { Schemas } from "./types";

// 1. 无参 GET：响应应推导为 TodayResponse
const today = await request("get", "/api/v1/today");
const _week: number | null = today.teaching_week;
const _courses: Schemas["CourseOccurrence"][] = today.courses;

// 2. 路径参数：缺少 ddl_id 应报错
// @ts-expect-error 路径参数必填
await request("post", "/api/v1/ddls/{ddl_id}/complete");

// 3. 路径参数：正确传入
await request("post", "/api/v1/ddls/{ddl_id}/complete", { path: { ddl_id: "uuid" } });

// 4. 请求体必填字段：缺 title 应报错
// @ts-expect-error title 为必填
await request("post", "/api/v1/ddls", { body: { kind: "assignment" } });

// 5. 查询参数：契约未声明的参数应报错
// @ts-expect-error today 没有查询参数
await request("get", "/api/v1/today", { query: { foo: 1 } });

// 6. 管理端分页查询
const users = await request("get", "/api/admin/users", { query: { page: 1, page_size: 20 } });
const _total: number = users.meta.total;

export { _week, _courses, _total };

/** 课程详情已接入的内容页签；顺序也是桌面与移动端的展示顺序。 */
export const COURSE_TABS = ["materials", "qa", "minutes", "todos", "exams", "grades"] as const;

export type CourseTab = (typeof COURSE_TABS)[number];

/** 课程详情 URL 中的定位参数；全部可选，保证旧链接和普通课程入口仍可打开。 */
export interface CourseDetailSearch {
  tab?: CourseTab;
  material?: string;
  exam?: string;
  grade?: string;
}

/** 把未知查询参数收窄为合法页签；缺省或被篡改时回到课程资料。 */
export function parseCourseTab(value: unknown): CourseTab {
  return typeof value === "string" && COURSE_TABS.includes(value as CourseTab)
    ? (value as CourseTab)
    : "materials";
}

/** 只接受短 ID，避免把整段正文或外部地址带入页面查询状态。 */
function readEntityId(value: unknown): string | undefined {
  return typeof value === "string" && value.length <= 36 && value.length > 0 ? value : undefined;
}

/** 解析课程详情查询参数，供路由校验和全局搜索深链复用。 */
export function validateCourseSearch(search: Record<string, unknown>): CourseDetailSearch {
  return {
    tab: parseCourseTab(search.tab),
    material: readEntityId(search.material),
    exam: readEntityId(search.exam),
    grade: readEntityId(search.grade),
  };
}

import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { request, type Schemas } from "@xuewei/api-client";
import { toast } from "sonner";
import { friendlyErrorMessage } from "../components/page-state";

/** 考试与成绩查询键统一收口，课程页和学业总览共享缓存。 */
export const academicKeys = {
  exams: (courseId?: string) => ["exams", courseId ?? "all"] as const,
  grades: (courseId?: string) => ["grades", courseId ?? "all"] as const,
  summary: (semesterId?: string, scale?: number) =>
    ["grades", "summary", semesterId ?? "all", scale ?? 4] as const,
};

/** 读取考试；课程页只看本课程，学业总览读取全部。 */
export function useExams(courseId?: string) {
  return useQuery({
    queryKey: academicKeys.exams(courseId),
    queryFn: () =>
      request("get", "/api/v1/exams", {
        // all：手动录入但仍待核对的考试也要展示，否则用户无法确认或继续编辑。
        query: {
          course_id: courseId,
          status: "all",
          confirmation_status: "all",
          limit: 200,
        },
      }),
  });
}

/** 读取成绩；课程页只看本课程。 */
export function useGrades(courseId?: string) {
  return useQuery({
    queryKey: academicKeys.grades(courseId),
    queryFn: () =>
      request("get", "/api/v1/grades", {
        query: { course_id: courseId, limit: 200 },
      }),
  });
}

/** 读取成绩汇总；scale 仅支持后端约定的 4.0 / 5.0。 */
export function useGradeSummary(scale: 4 | 5 = 4, semesterId?: string) {
  return useQuery({
    queryKey: academicKeys.summary(semesterId, scale),
    queryFn: () =>
      request("get", "/api/v1/grades/summary", {
        query: { scale, semester_id: semesterId },
      }),
  });
}

/** 当前学期列表用于考试/成绩表单自动补全 semester_id。 */
export function useSemesters() {
  return useQuery({
    queryKey: ["semesters"],
    queryFn: () => request("get", "/api/v1/semesters"),
    staleTime: 5 * 60_000,
  });
}

/** 考试写操作成功后使所有考试与今日数据失效，避免首页倒计时残留。 */
function useInvalidateAcademic() {
  const queryClient = useQueryClient();
  return async () => {
    await Promise.all([
      queryClient.invalidateQueries({ queryKey: ["exams"] }),
      queryClient.invalidateQueries({ queryKey: ["grades"] }),
      queryClient.invalidateQueries({ queryKey: ["today"] }),
    ]);
  };
}

/** 创建、修改考试的统一 mutation；不传 examId 时创建。 */
export function useSaveExam(examId?: string) {
  const invalidate = useInvalidateAcademic();
  return useMutation({
    mutationFn: (body: Schemas["ExamCreate"] | Schemas["ExamUpdate"]) =>
      examId
        ? request("patch", "/api/v1/exams/{exam_id}", {
            path: { exam_id: examId },
            body: body as Schemas["ExamUpdate"],
          })
        : request("post", "/api/v1/exams", { body: body as Schemas["ExamCreate"] }),
    onSuccess: async () => {
      await invalidate();
      toast.success(examId ? "考试安排已更新" : "考试已加入日程");
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "考试保存失败，请检查填写内容")),
  });
}

/** 删除考试；成绩中的 exam_id 会由后端置空，不删除成绩本身。 */
export function useDeleteExam() {
  const invalidate = useInvalidateAcademic();
  return useMutation({
    mutationFn: (examId: string) =>
      request("delete", "/api/v1/exams/{exam_id}", { path: { exam_id: examId } }),
    onSuccess: async () => {
      await invalidate();
      toast.success("考试安排已删除，关联成绩仍保留");
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "删除失败，请稍后重试")),
  });
}

/** 创建、修改成绩。 */
export function useSaveGrade(gradeId?: string) {
  const invalidate = useInvalidateAcademic();
  return useMutation({
    mutationFn: (body: Schemas["GradeCreate"] | Schemas["GradeUpdate"]) =>
      gradeId
        ? request("patch", "/api/v1/grades/{grade_id}", {
            path: { grade_id: gradeId },
            body: body as Schemas["GradeUpdate"],
          })
        : request("post", "/api/v1/grades", { body: body as Schemas["GradeCreate"] }),
    onSuccess: async () => {
      await invalidate();
      toast.success(gradeId ? "成绩已更新" : "成绩已录入");
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "成绩保存失败，请检查分数和学分")),
  });
}

/** 删除一条成绩记录；汇总将由后端重新计算。 */
export function useDeleteGrade() {
  const invalidate = useInvalidateAcademic();
  return useMutation({
    mutationFn: (gradeId: string) =>
      request("delete", "/api/v1/grades/{grade_id}", { path: { grade_id: gradeId } }),
    onSuccess: async () => {
      await invalidate();
      toast.success("成绩记录已删除");
    },
    onError: (error) => toast.error(friendlyErrorMessage(error, "删除失败，请稍后重试")),
  });
}

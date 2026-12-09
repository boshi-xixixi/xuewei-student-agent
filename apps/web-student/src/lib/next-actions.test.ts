import type { Schemas } from "@xuewei/api-client";
import { describe, expect, it } from "vitest";
import { buildNextActions, buildTodoQuestion } from "./next-actions";

type Todo = Schemas["DdlOut"];
type Notice = Schemas["NoticeOut"];
type Recording = Schemas["RecordingOut"];
type Minute = Schemas["MinuteListItem"];

/** 构造测试所需的最小待办，其余字段不参与建议规则。 */
function todo(id: string, overrides: Partial<Todo> = {}): Todo {
  return {
    id,
    title: `待办 ${id}`,
    status: "pending",
    due_at: null,
    is_overdue: false,
    ...overrides,
  } as Todo;
}

/** 构造测试所需的最小通知，默认尚未确认。 */
function notice(id: string, overrides: Partial<Notice> = {}): Notice {
  return {
    id,
    confirmed_at: null,
    created_at: "2026-12-07T08:00:00+08:00",
    ...overrides,
  } as Notice;
}

/** 构造一段已上传音频的课堂录音。 */
function recording(id: string, overrides: Partial<Recording> = {}): Recording {
  return {
    id,
    purpose: "class",
    audio_uploaded_at: "2026-12-07T08:00:00+08:00",
    asr_status: "completed",
    ...overrides,
  } as Recording;
}

/** 构造一条已就绪纪要；其 recording_id 用于排除已整理录音。 */
function minute(recordingId: string): Minute {
  return { id: `minute-${recordingId}`, recording_id: recordingId, status: "ready" } as Minute;
}

describe("buildNextActions", () => {
  it("优先建议最近截止且仍待完成的待办", () => {
    const actions = buildNextActions({
      todos: [
        todo("later", { title: "较晚任务", due_at: "2026-12-10T18:00:00+08:00" }),
        todo("sooner", { title: "最近任务", due_at: "2026-12-08T18:00:00+08:00" }),
        todo("done", { status: "completed", due_at: "2026-12-07T18:00:00+08:00" }),
      ],
    });

    expect(actions[0]).toMatchObject({ id: "todo-sooner" });
    expect(actions[0].question).toContain("最近任务");
  });

  it("逾期待办使用补救话术，而不是继续催促", () => {
    const question = buildTodoQuestion(todo("old", { title: "补交实验报告", is_overdue: true }));
    expect(question).toContain("怎么补救");
    expect(question).not.toContain("现在就能开始的几步");
  });

  it("待确认通知排在录音之前，已确认通知不再提示", () => {
    const actions = buildNextActions({
      notices: [
        notice("confirmed", { confirmed_at: "2026-12-07T09:00:00+08:00" }),
        notice("pending", {
          items: [{ title: "提交请假条", selected: true, confirmed: false }] as Notice["items"],
        }),
      ],
      recordings: [recording("r1")],
    });

    expect(actions[0].id).toBe("notice-pending");
    expect(actions[0].question).toContain("提交请假条");
    expect(actions[1].id).toBe("recordings-pending");
  });

  it("已有纪要的录音不再提示整理，转写中使用真实状态话术", () => {
    const actions = buildNextActions({
      recordings: [recording("done")],
      minutes: [minute("done")],
    });
    expect(actions.some((action) => action.id === "recordings-pending")).toBe(false);

    const processing = buildNextActions({
      recordings: [recording("processing", { asr_status: "transcribing" })],
      minutes: [],
    });
    expect(processing[0]).toMatchObject({
      id: "recordings-pending",
      label: "录音正在转写，完成后再整理纪要",
    });
  });

  it("空数据仍提供通用问题，并遵守数量上限", () => {
    expect(buildNextActions({})).toHaveLength(2);
    expect(buildNextActions({ limit: 1 })[0].id).toBe("week-homework");
    expect(buildNextActions({ limit: 0 })).toEqual([]);
  });
});

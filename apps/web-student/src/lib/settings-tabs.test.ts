import { describe, expect, it } from "vitest";
import {
  getPageCount,
  paginateSettingsItems,
  parseSettingsTab,
  SETTINGS_TABS,
} from "./settings-tabs";

describe("设置页签", () => {
  it("只接受已注册分组，未知值和空值回退账号", () => {
    expect(parseSettingsTab("notifications")).toBe("notifications");
    expect(parseSettingsTab("unknown")).toBe("account");
    expect(parseSettingsTab(undefined)).toBe("account");
    expect(SETTINGS_TABS.map((tab) => tab.id)).toEqual([
      "account",
      "notifications",
      "data",
      "support",
    ]);
  });
});

describe("设置长列表分页", () => {
  it("每页 5 条并保留正确的总页数", () => {
    const result = paginateSettingsItems(
      Array.from({ length: 12 }, (_, i) => i),
      1,
    );
    expect(result.items).toEqual([0, 1, 2, 3, 4]);
    expect(result.pageCount).toBe(3);
    expect(getPageCount(0)).toBe(1);
  });

  it("越界页码收敛到最后一页，删除末页后不会空白", () => {
    const result = paginateSettingsItems(
      Array.from({ length: 6 }, (_, i) => i),
      9,
    );
    expect(result.page).toBe(2);
    expect(result.items).toEqual([5]);
    expect(paginateSettingsItems([], 2)).toEqual({ items: [], page: 1, pageCount: 1 });
  });
});

import { describe, expect, it } from "vitest";
import { experimentEventProps, WEB_HOME_EXPERIMENT_KEY } from "./experiments";

describe("首页实验事件属性", () => {
  it("使用与后端一致的实验 key，并附带当前变体和来源", () => {
    expect(WEB_HOME_EXPERIMENT_KEY).toBe("web_home_bento");
    expect(experimentEventProps({ variant: "b", source: "manual" })).toEqual({
      experiment_key: "web_home_bento",
      variant: "b",
      source: "manual",
    });
  });

  it("实验配置尚未返回时不附加属性，避免把默认 A 误记为曝光或转化", () => {
    expect(experimentEventProps(undefined)).toEqual({});
  });
});

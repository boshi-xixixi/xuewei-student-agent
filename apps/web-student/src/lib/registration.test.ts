import { describe, expect, it } from "vitest";
import {
  getLoginRegistrationCopy,
  getRegistrationAccess,
  normalizeRegistrationForm,
  type RegistrationFormValues,
  validateRegistrationForm,
} from "./registration";

/** 构造合法表单，单测只覆盖当前用例需要修改的字段。 */
function validForm(overrides: Partial<RegistrationFormValues> = {}): RegistrationFormValues {
  return {
    email: "student@example.com",
    displayName: "同学",
    password: "study123",
    confirmPassword: "study123",
    ...overrides,
  };
}

describe("注册状态", () => {
  it("只有 enabled 且 open 时才开放注册", () => {
    expect(
      getRegistrationAccess({ enabled: true, mode: "open" }, { isPending: false, hasError: false }),
    ).toBe("open");
    expect(
      getRegistrationAccess(
        { enabled: false, mode: "invite_only" },
        { isPending: false, hasError: false },
      ),
    ).toBe("invite_only");
  });

  it("状态组合矛盾、缺数据或查询失败时按未知处理，不默认开放", () => {
    expect(
      getRegistrationAccess(
        { enabled: true, mode: "invite_only" },
        { isPending: false, hasError: false },
      ),
    ).toBe("unknown");
    expect(
      getRegistrationAccess(
        { enabled: false, mode: "open" },
        { isPending: false, hasError: false },
      ),
    ).toBe("unknown");
    expect(getRegistrationAccess(undefined, { isPending: true, hasError: false })).toBe("loading");
    expect(getRegistrationAccess(undefined, { isPending: false, hasError: false })).toBe("unknown");
    expect(
      getRegistrationAccess({ enabled: true, mode: "open" }, { isPending: false, hasError: true }),
    ).toBe("unknown");
  });

  it("登录页开放时显示创建账号，邀请制不再声称只能找管理员", () => {
    const openCopy = getLoginRegistrationCopy("open");
    expect(openCopy.showLink).toBe(true);
    expect(openCopy.linkLabel).toBe("创建账号");
    expect(openCopy.prompt).not.toContain("找管理员发号");

    const inviteCopy = getLoginRegistrationCopy("invite_only");
    expect(inviteCopy.description).toContain("管理员发放");
    expect(inviteCopy.prompt).toContain("邀请制");
    expect(inviteCopy.showLink).toBe(true);

    const unknownCopy = getLoginRegistrationCopy("unknown");
    expect(unknownCopy.prompt).toContain("暂时无法确认");
    expect(unknownCopy.showLink).toBe(true);
  });
});

describe("注册表单规范化", () => {
  it("邮箱去空格并转小写，昵称去首尾空白，密码保持原样", () => {
    const normalized = normalizeRegistrationForm(
      validForm({
        email: " Student@Example.COM ",
        displayName: "  小 学委  ",
        password: " Study 123 ",
        confirmPassword: " Study 123 ",
      }),
    );

    expect(normalized).toEqual({
      email: "student@example.com",
      displayName: "小 学委",
      password: " Study 123 ",
      confirmPassword: " Study 123 ",
    });
  });
});

describe("注册表单校验", () => {
  it("接受合法邮箱、可选昵称和符合规则的密码", () => {
    expect(validateRegistrationForm(validForm())).toEqual({});
    expect(validateRegistrationForm(validForm({ displayName: "" }))).toEqual({});
  });

  it("分别提示邮箱为空和格式错误", () => {
    expect(validateRegistrationForm(validForm({ email: "" })).email).toBe("请输入邮箱");
    expect(validateRegistrationForm(validForm({ email: "not-an-email" })).email).toContain("有效");
    expect(validateRegistrationForm(validForm({ email: "a@b" })).email).toContain("有效");
  });

  it("校验昵称最长 80 个字符", () => {
    expect(
      validateRegistrationForm(validForm({ displayName: "学".repeat(81) })).displayName,
    ).toContain("80");
  });

  it("拒绝短密码、纯字母、纯数字和超长密码", () => {
    expect(validateRegistrationForm(validForm({ password: "abc123" })).password).toContain(
      "至少 8 位",
    );
    expect(validateRegistrationForm(validForm({ password: "abcdefgh" })).password).toContain(
      "字母和数字",
    );
    expect(validateRegistrationForm(validForm({ password: "12345678" })).password).toContain(
      "字母和数字",
    );
    expect(
      validateRegistrationForm(validForm({ password: `a1${"x".repeat(127)}` })).password,
    ).toContain("128");
  });

  it("确认密码必填且必须与密码一致", () => {
    expect(validateRegistrationForm(validForm({ confirmPassword: "" })).confirmPassword).toBe(
      "请再次输入密码",
    );
    expect(
      validateRegistrationForm(validForm({ confirmPassword: "different123" })).confirmPassword,
    ).toContain("不一致");
  });

  it("一次返回多个字段错误，供页面聚焦首个错误并逐项展示", () => {
    const errors = validateRegistrationForm({
      email: "",
      displayName: "学".repeat(81),
      password: "short",
      confirmPassword: "",
    });

    expect(Object.keys(errors)).toEqual(["email", "displayName", "password", "confirmPassword"]);
  });
});

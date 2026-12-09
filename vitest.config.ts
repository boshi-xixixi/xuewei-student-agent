import { defineConfig } from "vitest/config";

/**
 * 单元测试配置。
 * 只跑 packages 与 apps 下的 *.test.ts，不碰 Flutter、Python 与原型目录。
 */
export default defineConfig({
  test: {
    include: ["packages/**/*.test.ts", "apps/**/*.test.ts"],
    exclude: ["**/node_modules/**", "**/dist/**", "**/.turbo/**"],
    environment: "node",
  },
});

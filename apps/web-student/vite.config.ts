import { readdirSync, readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { gzipSync } from "node:zlib";
import tailwindcss from "@tailwindcss/vite";
import react from "@vitejs/plugin-react";
import { defineConfig, type Plugin } from "vite";

/**
 * 为构建后的 JS/CSS 生成同名 .gz 文件。
 * nginx 已开启 gzip_static，可直接发送预压缩产物，避免每次请求重复压缩。
 */
function precompressAssets(): Plugin {
  return {
    name: "xuewei-precompress-assets",
    apply: "build",
    closeBundle() {
      const assetsDir = fileURLToPath(new URL("./dist/assets", import.meta.url));
      for (const filename of readdirSync(assetsDir)) {
        if (!/\.(?:js|css)$/.test(filename)) continue;
        const source = readFileSync(`${assetsDir}/${filename}`);
        writeFileSync(`${assetsDir}/${filename}.gz`, gzipSync(source, { level: 9 }));
      }
    },
  };
}

/**
 * 学生端构建配置。
 * 开发期把 /api 代理到后端，避免跨域与 Host 校验问题；
 * 生产期同源部署，VITE_API_BASE_URL 留空即可。
 */
export default defineConfig({
  plugins: [react(), tailwindcss(), precompressAssets()],
  server: {
    proxy: {
      "/api": {
        target: process.env.VITE_API_PROXY_TARGET ?? "http://127.0.0.1:8000",
        changeOrigin: true,
        // 测试环境按 Host 路由：直连 IP 会 404，需要显式带上域名
        headers: process.env.VITE_API_PROXY_HOST
          ? { Host: process.env.VITE_API_PROXY_HOST }
          : undefined,
      },
    },
  },
  build: {
    // 学生端定位是轻量只读视图，体积超标要立刻发现
    chunkSizeWarningLimit: 400,
    rolldownOptions: {
      output: {
        codeSplitting: {
          groups: [
            // React 运行时：几乎不变，单独成块可长期缓存
            { name: "vendor-react", test: /node_modules[\\/]react(-dom)?[\\/]/, priority: 30 },
            // 路由与数据缓存分开：公开介绍页不应下载 React Query
            {
              name: "vendor-query",
              test: /node_modules[\\/]@tanstack[\\/]react-query[\\/]/,
              priority: 22,
            },
            {
              name: "vendor-query-core",
              test: /node_modules[\\/]@tanstack[\\/]query-core[\\/]/,
              priority: 21,
            },
            {
              name: "vendor-router",
              test: /node_modules[\\/]@tanstack[\\/]/,
              priority: 20,
            },
            // 动效库：体积较大，与业务代码分开缓存
            { name: "vendor-motion", test: /node_modules[\\/]motion(-dom)?[\\/]/, priority: 10 },
          ],
        },
      },
    },
  },
});

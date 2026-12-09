import tailwindcss from "@tailwindcss/vite";
import react from "@vitejs/plugin-react";
import { defineConfig } from "vite";

/**
 * 管理端构建配置。
 * 开发期把 /api 代理到后端；生产期同源部署，VITE_API_BASE_URL 留空即可。
 */
export default defineConfig({
  // 管理端挂在同域的 /admin/ 子路径下，与学生端共用一个域名
  base: "/admin/",
  plugins: [react(), tailwindcss()],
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
    chunkSizeWarningLimit: 700,
    rolldownOptions: {
      output: {
        codeSplitting: {
          groups: [
            { name: "vendor-react", test: /node_modules[\\/]react(-dom)?[\\/]/, priority: 30 },
            { name: "vendor-tanstack", test: /node_modules[\\/]@tanstack[\\/]/, priority: 20 },
            // ECharts 体积大且只在概览页用，单独成块
            { name: "vendor-echarts", test: /node_modules[\\/]echarts[\\/]/, priority: 15 },
            { name: "vendor-motion", test: /node_modules[\\/]motion(-dom)?[\\/]/, priority: 10 },
          ],
        },
      },
    },
  },
});

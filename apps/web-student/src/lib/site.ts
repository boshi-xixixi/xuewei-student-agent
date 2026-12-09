/**
 * 站点级配置。
 * 下载地址通过构建期环境变量注入，缺省时如实显示「内测中」，不放假二维码。
 */
export const siteConfig = {
  /** Android APK / 应用商店地址 */
  androidUrl: import.meta.env.VITE_ANDROID_DOWNLOAD_URL ?? "",
  /** iOS TestFlight / App Store 地址 */
  iosUrl: import.meta.env.VITE_IOS_DOWNLOAD_URL ?? "",
  /** 安装包二维码图片地址（可选，需放在 public 下或使用同域地址） */
  qrImageUrl: import.meta.env.VITE_APP_QR_IMAGE_URL ?? "",
  /** 备案号，取得后展示在页脚，例如「京ICP备xxxxxxxx号」 */
  icp: import.meta.env.VITE_ICP_NUMBER ?? "",
};

/** 是否配置了至少一个可下载地址 */
export const hasDownload = Boolean(siteConfig.androidUrl || siteConfig.iosUrl);

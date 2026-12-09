/** 六种女生学委表情，素材来自 assets/logo/expressions-girl */
export type MascotExpression = "default" | "strict" | "gentle" | "anxious" | "done" | "sleepy";

export interface XueweiMascotProps {
  /** 表情，默认微笑 */
  expression?: MascotExpression;
  /** 尺寸（像素），默认 120 */
  size?: number;
  /** 是否使用圆角纸底；小尺寸头像会自动裁切为圆形 */
  tiled?: boolean;
  className?: string;
}

/** 表情对应的中文名称，供无障碍标签使用。 */
const EXPRESSION_LABELS: Record<MascotExpression, string> = {
  default: "默认",
  strict: "认真提醒",
  gentle: "耐心答疑",
  anxious: "着急提醒",
  done: "开心完成",
  sleepy: "困倦休息",
};

/**
 * 女生学委角色。
 *
 * 小尺寸使用圆形裁切，保证导航和消息头像优先露出脸部；
 * 大尺寸保留完整方形暖米底，用于登录、空状态和下载引导。
 */
export function XueweiMascot({
  expression = "default",
  size = 120,
  tiled = false,
  className,
}: XueweiMascotProps) {
  const isAvatar = size < 72;
  const label = `学委·${EXPRESSION_LABELS[expression]}表情`;
  const source = `/expressions/${expression}.webp`;

  if (isAvatar) {
    return (
      <span
        className={className}
        role="img"
        aria-label={label}
        style={{
          display: "inline-flex",
          width: size,
          height: size,
          flex: "0 0 auto",
          overflow: "hidden",
          borderRadius: "50%",
          background: "#F4E4D1",
          verticalAlign: "middle",
        }}
      >
        <img
          src={source}
          width={size}
          height={size}
          alt=""
          draggable={false}
          style={{
            display: "block",
            width: "100%",
            height: "100%",
            objectFit: "cover",
            // 在圆形容器内放大脸部，同时避免缩放影响外部布局尺寸。
            transform: "scale(1.32) translateY(3%)",
            transformOrigin: "50% 42%",
          }}
        />
      </span>
    );
  }

  return (
    <img
      src={source}
      width={size}
      height={size}
      className={className}
      alt={label}
      draggable={false}
      style={{
        display: "block",
        width: size,
        height: size,
        flex: "0 0 auto",
        objectFit: "cover",
        borderRadius: tiled ? Math.round(size * 0.22) : 0,
      }}
    />
  );
}

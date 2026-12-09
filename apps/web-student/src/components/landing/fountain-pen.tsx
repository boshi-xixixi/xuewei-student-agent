/**
 * 桌面上的钢笔插画。
 * 全部使用现有设计 token 的 SVG 纯色，无渐变、纹理和外部图片；
 * 作为装饰元素对辅助技术隐藏，避免重复朗读。
 */
export function FountainPen({ className }: { className?: string }) {
  return (
    <svg viewBox="0 0 180 460" className={className} aria-hidden="true" focusable="false">
      <g className="landing-pen-body">
        <rect x="61" y="24" width="58" height="222" rx="27" />
      </g>
      <path
        d="M73 45 Q90 34 107 45"
        fill="none"
        className="landing-pen-highlight"
        strokeWidth="2"
        strokeLinecap="round"
      />
      <rect x="61" y="218" width="58" height="12" className="landing-pen-band" />
      <path d="M68 238 H112 L105 302 H75 Z" className="landing-pen-grip" strokeWidth="1.5" />
      <path
        d="M75 302 H105 L98 359 L90 394 L82 359 Z"
        className="landing-pen-nib"
        strokeWidth="1.5"
        strokeLinejoin="round"
      />
      <path d="M90 306 V374" className="landing-pen-line" strokeWidth="1.2" />
      <circle cx="90" cy="331" r="4" className="landing-pen-hole" />
      <path
        d="M83 360 L90 374 L97 360"
        fill="none"
        className="landing-pen-line"
        strokeWidth="1.2"
      />
    </svg>
  );
}

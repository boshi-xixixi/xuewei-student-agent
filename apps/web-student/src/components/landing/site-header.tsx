import { Link } from "@tanstack/react-router";
import { Icon } from "@xuewei/ui/components/icon";
import { ArrowRight, Menu, X } from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { XueweiMascot } from "../xuewei-mascot";

/** 落地页导航项，顺序与页面区块保持一致 */
const SECTION_ITEMS = [
  { id: "workflow", label: "学习流" },
  { id: "evidence", label: "依据与原则" },
  { id: "download", label: "下载" },
] as const;

/**
 * 落地页顶部导航。
 * 滚动后显示纸色背景，并根据阅读位置标记当前区块；移动端提供可关闭的菜单。
 */
export function SiteHeader() {
  const [scrolled, setScrolled] = useState(false);
  const [activeSection, setActiveSection] = useState("");
  const [menuOpen, setMenuOpen] = useState(false);
  const headerRef = useRef<HTMLElement>(null);
  const menuButtonRef = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    let frame = 0;

    /** 根据滚动位置更新导航底色和当前区块，使用 rAF 避免高频读取布局 */
    function updateFromScroll() {
      const scrollY = window.scrollY;
      setScrolled(scrollY > 16);

      const marker = scrollY + 144;
      let current = "";
      for (const item of SECTION_ITEMS) {
        const section = document.getElementById(item.id);
        if (!section) continue;
        const top = section.getBoundingClientRect().top + scrollY;
        if (top <= marker) current = item.id;
      }

      // 接近页底时固定高亮下载区，避免最后一个区块因高度不足无法进入判定线
      const nearBottom = window.innerHeight + scrollY >= document.documentElement.scrollHeight - 8;
      if (nearBottom) current = "download";
      setActiveSection(current);

      if (window.innerWidth > 900) setMenuOpen(false);
    }

    /** 合并同一帧内的多次滚动事件 */
    function handleScroll() {
      cancelAnimationFrame(frame);
      frame = requestAnimationFrame(updateFromScroll);
    }

    updateFromScroll();
    window.addEventListener("scroll", handleScroll, { passive: true });
    window.addEventListener("resize", handleScroll);
    return () => {
      cancelAnimationFrame(frame);
      window.removeEventListener("scroll", handleScroll);
      window.removeEventListener("resize", handleScroll);
    };
  }, []);

  useEffect(() => {
    if (!menuOpen) return;

    /** Escape 关闭移动菜单，并把焦点还给菜单按钮 */
    function handleKeyDown(event: KeyboardEvent) {
      if (event.key !== "Escape") return;
      setMenuOpen(false);
      menuButtonRef.current?.focus();
    }

    /** 点击导航外部时收起菜单，避免面板一直遮挡正文 */
    function handlePointerDown(event: PointerEvent) {
      if (!headerRef.current?.contains(event.target as Node)) setMenuOpen(false);
    }

    document.addEventListener("keydown", handleKeyDown);
    document.addEventListener("pointerdown", handlePointerDown);
    return () => {
      document.removeEventListener("keydown", handleKeyDown);
      document.removeEventListener("pointerdown", handlePointerDown);
    };
  }, [menuOpen]);

  /** 点击页内导航后收起移动菜单 */
  function handleNavigate() {
    setMenuOpen(false);
  }

  return (
    <header
      ref={headerRef}
      className={`landing-header${scrolled ? " is-scrolled" : ""}${menuOpen ? " menu-is-open" : ""}`}
    >
      <div className="landing-nav-inner">
        <Link to="/" className="landing-brand" aria-label="学委首页">
          <XueweiMascot size={32} />
          <span>学委</span>
        </Link>

        <nav className="landing-desktop-nav" aria-label="页面导航">
          {SECTION_ITEMS.map((item) => (
            <a
              key={item.id}
              href={`#${item.id}`}
              className={activeSection === item.id ? "is-active" : undefined}
              aria-current={activeSection === item.id ? "location" : undefined}
            >
              {item.label}
            </a>
          ))}
        </nav>

        <div className="landing-nav-actions">
          <Link to="/login" className="landing-login-link">
            登录
          </Link>
          <Link to="/register" className="landing-nav-cta">
            创建账号
            <Icon icon={ArrowRight} size="sm" />
          </Link>
          <button
            ref={menuButtonRef}
            type="button"
            className="landing-menu-toggle"
            aria-label={menuOpen ? "关闭页面菜单" : "打开页面菜单"}
            aria-expanded={menuOpen}
            aria-controls="landing-mobile-menu"
            onClick={() => setMenuOpen((open) => !open)}
          >
            <Icon icon={menuOpen ? X : Menu} size="md" />
          </button>
        </div>
      </div>

      {menuOpen ? (
        <nav id="landing-mobile-menu" className="landing-mobile-nav" aria-label="移动端页面导航">
          {SECTION_ITEMS.map((item) => (
            <a
              key={item.id}
              href={`#${item.id}`}
              className={activeSection === item.id ? "is-active" : undefined}
              aria-current={activeSection === item.id ? "location" : undefined}
              onClick={handleNavigate}
            >
              {item.label}
            </a>
          ))}
          <Link to="/register" onClick={handleNavigate}>
            创建账号 / 查看注册方式
          </Link>
          <Link to="/login" onClick={handleNavigate}>
            登录已有账号
          </Link>
        </nav>
      ) : null}
    </header>
  );
}

/**
 * 学委 · Web 端共享组件与设计 token 出口。
 * 样式入口：import "@xuewei/ui/styles.css"
 */

export { Avatar, type AvatarProps } from "./components/avatar";
export { Button, type ButtonProps } from "./components/button";
export {
  Card,
  CardBody,
  CardHeader,
  type CardHeaderProps,
  type CardProps,
} from "./components/card";
export { Checkbox, type CheckboxProps } from "./components/checkbox";
export { CountUp, type CountUpProps } from "./components/count-up";
export { EmptyState, type EmptyStateProps } from "./components/empty";
export { Icon, type IconProps } from "./components/icon";
export { Input, type InputProps } from "./components/input";
export { MetricCard, type MetricCardProps } from "./components/metric-card";
export { Progress, type ProgressProps } from "./components/progress";
export { RemindCard, type RemindCardProps } from "./components/remind-card";
export { Skeleton, SkeletonList, type SkeletonProps } from "./components/skeleton";
export { Switch, type SwitchProps } from "./components/switch";
export { Tag, type TagProps } from "./components/tag";
export { cn } from "./lib/cn";
export {
  daysAgoDate,
  formatDate,
  formatDateTime,
  formatTime,
  formatTimeWithSeconds,
  todayDate,
} from "./lib/date";
export {
  applyThemeMode,
  getThemeMode,
  initTheme,
  setThemeMode,
  type ThemeMode,
} from "./lib/theme";

export {
  MotionProvider,
  PageTransition,
  type PageTransitionProps,
  Stagger,
  StaggerItem,
  type StaggerItemProps,
  type StaggerProps,
} from "./motion/primitives";

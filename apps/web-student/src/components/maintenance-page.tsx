import { Button, Icon } from "@xuewei/ui";
import { Wrench } from "lucide-react";
import { useState } from "react";
import { useLogout } from "../lib/auth";

/** 维护页不请求任何学生业务数据；仅保留重试和退出登录。 */
export function MaintenancePage({ message }: { message: string }) {
  const logout = useLogout();
  const [checking, setChecking] = useState(false);

  /** 刷新整个应用，重新读取公开维护状态与当前会话。 */
  function retry() {
    setChecking(true);
    window.location.reload();
  }

  return (
    <main className="flex min-h-screen items-center justify-center bg-paper px-5 py-10">
      <section className="w-full max-w-lg rounded-card border border-line bg-surface p-7 text-center sm:p-10">
        <span className="mx-auto flex h-12 w-12 items-center justify-center rounded-btn bg-pen-soft text-pen">
          <Icon icon={Wrench} size="lg" />
        </span>
        <p className="mt-5 text-[12px] font-semibold text-pen">临时维护</p>
        <h1 className="mt-2 text-page-title font-semibold tracking-[-0.035em] text-ink">
          学委正在休整一下
        </h1>
        <p className="mx-auto mt-4 max-w-md whitespace-pre-wrap break-words text-[14px] leading-[1.9] text-pencil">
          {message}
        </p>
        <p className="mt-3 text-[12px] text-pencil">
          课程、待办、纪要等已保存数据不会受影响。恢复后点击重试即可回到今日。
        </p>
        <div className="mt-7 flex flex-wrap justify-center gap-3">
          <Button onClick={retry} disabled={checking}>
            重新检查
          </Button>
          <Button variant="secondary" disabled={logout.isPending} onClick={() => logout.mutate()}>
            退出登录
          </Button>
        </div>
      </section>
    </main>
  );
}

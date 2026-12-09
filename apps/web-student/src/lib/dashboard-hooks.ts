import { useQuery, useQueryClient } from "@tanstack/react-query";
import { request } from "@xuewei/api-client";
import { useCallback, useEffect, useRef, useState } from "react";
import { toast } from "sonner";
import { friendlyErrorMessage } from "../components/page-state";
import {
  type DashboardConfig,
  markDashboardSynced,
  parseDashboardConfig,
  readDashboardLocal,
  saveDashboardConfig,
} from "./dashboard";

/** 看板配置的同步状态；保存中与待重试都不影响页面继续操作。 */
export type DashboardSyncState = "loading" | "synced" | "saving" | "error";

/** 防抖等待时间，避免拖拽排序或连续切换时产生大量写请求。 */
const SAVE_DEBOUNCE_MS = 600;

/**
 * 今日看板配置：先显示本机缓存，再与云端合并。
 * 本机存在未同步修改时优先上传，否则采用云端配置；编辑后防抖保存。
 */
export function useDashboardConfig(userId: string | undefined) {
  const queryClient = useQueryClient();
  const [config, setConfigState] = useState<DashboardConfig>(
    () => readDashboardLocal(userId).config,
  );
  const [syncState, setSyncState] = useState<DashboardSyncState>("loading");
  const [activeUser, setActiveUser] = useState<string | undefined>(userId);
  const configRef = useRef(config);
  const initializedUser = useRef<string | null>(null);
  const revision = useRef(0);
  const saveTimer = useRef<number | null>(null);
  const saveQueue = useRef<Promise<void>>(Promise.resolve());

  const remote = useQuery({
    queryKey: ["users", "me", "dashboard", userId],
    queryFn: () => request("get", "/api/v1/users/me/dashboard"),
    enabled: Boolean(userId),
    staleTime: 30_000,
    retry: 1,
  });

  /** 更新当前配置引用，保证定时器和页面读取同一份顺序。 */
  const updateLocal = useCallback((next: DashboardConfig) => {
    configRef.current = next;
    setConfigState(next);
  }, []);

  /** 上传当前配置；若上传期间又发生编辑，不把旧版本标记为已同步。 */
  const flushSave = useCallback(
    async (expectedRevision = revision.current) => {
      if (!userId) return;
      if (saveTimer.current !== null) {
        window.clearTimeout(saveTimer.current);
        saveTimer.current = null;
      }
      const snapshot = configRef.current;
      setSyncState("saving");
      const send = async () => {
        try {
          const saved = await request("put", "/api/v1/users/me/dashboard", {
            body: { version: 1, widgets: snapshot.map((widget) => ({ ...widget })) },
          });
          const normalized = parseDashboardConfig(saved.config) ?? snapshot;
          if (expectedRevision === revision.current) {
            updateLocal(normalized);
            markDashboardSynced(userId, normalized);
            setSyncState("synced");
            queryClient.setQueryData(["users", "me", "dashboard", userId], saved);
          }
        } catch (error) {
          if (expectedRevision === revision.current) setSyncState("error");
          toast.error(friendlyErrorMessage(error, "看板配置暂未同步，已保存在本机"));
        }
      };
      // 串行提交，防止较慢的旧请求后返回并覆盖较新的云端配置。
      saveQueue.current = saveQueue.current.then(send, send);
      await saveQueue.current;
    },
    [queryClient, updateLocal, userId],
  );

  /** 立即写入本机并安排云端保存；连续编辑只提交最后一次。 */
  const setConfig = useCallback(
    (next: DashboardConfig) => {
      if (!userId) return;
      revision.current += 1;
      updateLocal(next);
      saveDashboardConfig(userId, next, true);
      setSyncState("saving");
      if (saveTimer.current !== null) window.clearTimeout(saveTimer.current);
      const expectedRevision = revision.current;
      saveTimer.current = window.setTimeout(() => {
        void flushSave(expectedRevision);
      }, SAVE_DEBOUNCE_MS);
    },
    [flushSave, updateLocal, userId],
  );

  // 账号切换时先读取该账号的本机配置，避免短暂显示上一个账号的看板。
  if (userId !== activeUser) {
    setActiveUser(userId);
    initializedUser.current = null;
    revision.current += 1;
    if (saveTimer.current !== null) {
      window.clearTimeout(saveTimer.current);
      saveTimer.current = null;
    }
    const local = readDashboardLocal(userId);
    updateLocal(local.config);
    setSyncState(userId ? "loading" : "synced");
  }

  useEffect(() => {
    return () => {
      if (saveTimer.current !== null) window.clearTimeout(saveTimer.current);
    };
  }, []);

  useEffect(() => {
    if (!userId || remote.isPending || initializedUser.current === userId) return;
    if (remote.isError) {
      setSyncState("error");
      return;
    }
    initializedUser.current = userId;
    const local = readDashboardLocal(userId);
    const cloud = parseDashboardConfig(remote.data?.config);

    // 未同步的本机修改优先；旧版本机配置没有 pending 标记，但云端为空时仍迁移。
    if (local.exists && (!cloud || local.pending)) {
      updateLocal(local.config);
      void flushSave(revision.current);
      return;
    }
    const next = cloud ?? local.config;
    updateLocal(next);
    markDashboardSynced(userId, next);
    setSyncState("synced");
  }, [flushSave, remote.data, remote.isError, remote.isPending, updateLocal, userId]);

  /** 云端读取失败时重新读取；保存失败时重试当前配置。 */
  function retrySync() {
    if (remote.isError && initializedUser.current !== userId) {
      void remote.refetch();
      return;
    }
    void flushSave(revision.current);
  }

  return { config, setConfig, syncState, retrySync };
}

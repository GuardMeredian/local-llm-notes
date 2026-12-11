import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useRef,
  useState,
  type ReactNode,
} from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Centrifuge, type ClientInfo, type Subscription } from "centrifuge";
import { api, getToken, type Chat, type Message, type User, type UserBrief } from "./api";
import { useToast } from "./toast";

/* ------------------------------------------------------------------ types */
export type ConnectionStatus = "idle" | "connecting" | "connected" | "disconnected";

interface TypingEntry {
  userId: number;
  name: string;
  at: number;
}

interface RealtimeValue {
  status: ConnectionStatus;
  /** id → краткая карточка пользователя из presence-канала */
  online: Map<number, UserBrief>;
  isOnline: (userId: number) => boolean;
  /** chat_id → пользователи, которые сейчас смотрят этот чат */
  viewers: Map<number, number[]>;
  /** chat_id → кто печатает */
  typing: Map<number, TypingEntry[]>;
  setActiveChat: (chatId: number | null) => void;
  retry: () => void;
}

const RealtimeContext = createContext<RealtimeValue | null>(null);

const TYPING_TTL = 4000;

/** connInfo приходит строкой в JSON-протоколе и объектом в protobuf — нормализуем. */
function infoOf(clientInfo: ClientInfo): (Partial<UserBrief> & { userId?: number }) {
  const raw = clientInfo.connInfo;
  let data: Record<string, unknown> = {};
  if (typeof raw === "string" && raw) {
    try {
      data = JSON.parse(raw) as Record<string, unknown>;
    } catch {
      data = {};
    }
  } else if (raw && typeof raw === "object") {
    data = raw as Record<string, unknown>;
  }
  const userId = Number(data.id ?? clientInfo.user ?? 0);
  return {
    userId,
    id: userId,
    username: String(data.username ?? ""),
    display_name: String(data.name ?? clientInfo.user ?? "Гость"),
    avatar_emoji: String(data.emoji ?? "🙂"),
    avatar_color: String(data.color ?? "violet"),
    is_online: true,
    role: "user",
  };
}

/**
 * Отписаться мало: centrifuge-js держит объект подписки в реестре, и
 * newSubscription на тот же канал бросит «Duplicate subscription».
 */
function dropSubscription(client: Centrifuge, channel: string) {
  const existing = client.getSubscription(channel);
  if (existing) {
    existing.unsubscribe();
    client.removeSubscription(existing);
  }
}

/* -------------------------------------------------------------- provider */
export function RealtimeProvider({ user, children }: { user: User; children: ReactNode }) {
  const queryClient = useQueryClient();
  const toast = useToast();

  const [status, setStatus] = useState<ConnectionStatus>("idle");
  const [online, setOnline] = useState<Map<number, UserBrief>>(new Map());
  const [viewers, setViewers] = useState<Map<number, number[]>>(new Map());
  const [typing, setTyping] = useState<Map<number, TypingEntry[]>>(new Map());
  const [activeChat, setActiveChatState] = useState<number | null>(null);
  const [attempt, setAttempt] = useState(0);

  const clientRef = useRef<Centrifuge | null>(null);
  const activeChatRef = useRef<number | null>(null);
  const meRef = useRef(user);
  meRef.current = user;
  const typingTimer = useRef<number | null>(null);
  const heartbeatTimer = useRef<number | null>(null);

  /* ------------------------------------------------- cache patch helpers */
  const patchMessages = useCallback((chatId: number, patch: (items: Message[]) => Message[]) => {
    queryClient.setQueryData<{ items: Message[]; has_more: boolean }>(["messages", chatId], (current) =>
      current ? { ...current, items: patch(current.items) } : current,
    );
  }, [queryClient]);

  const upsertChatPreview = useCallback((message: Message, bumpUnread: boolean) => {
    queryClient.setQueryData<Chat[]>(["chats"], (current) => {
      if (!current) return current;
      const next = current.map((chat) =>
        chat.id === message.chat_id
          ? { ...chat, last_message: message, unread: bumpUnread ? chat.unread + 1 : chat.unread }
          : chat,
      );
      next.sort((a, b) => (b.last_message?.id ?? 0) - (a.last_message?.id ?? 0));
      return next;
    });
  }, [queryClient]);

  const refreshChats = useCallback(() => {
    void queryClient.invalidateQueries({ queryKey: ["chats"] });
  }, [queryClient]);

  /* ------------------------------------------------- typing bookkeeping */
  const registerTyping = useCallback((chatId: number, entry: TypingEntry) => {
    setTyping((current) => {
      const list = current.get(chatId) ?? [];
      const next = list.filter((item) => item.userId !== entry.userId);
      if (entry.at > 0) next.push(entry);
      const map = new Map(current);
      map.set(chatId, next);
      return map;
    });
  }, []);

  useEffect(() => {
    typingTimer.current = window.setInterval(() => {
      setTyping((current) => {
        const now = Date.now();
        let changed = false;
        const map = new Map<number, TypingEntry[]>();
        for (const [chatId, list] of current) {
          const fresh = list.filter((entry) => now - entry.at < TYPING_TTL);
          if (fresh.length !== list.length) changed = true;
          if (fresh.length) map.set(chatId, fresh);
        }
        return changed ? map : current;
      });
    }, 1500);
    return () => {
      if (typingTimer.current) window.clearInterval(typingTimer.current);
    };
  }, []);

  /* ----------------------------------------------- channel event router */
  const handleChannelEvent = useCallback(
    (chatId: number, data: Record<string, unknown>) => {
      const kind = data.kind as string;

      if (kind === "message") {
        const message = data.message as Message;
        const mine = message.author?.id === meRef.current.id;
        patchMessages(chatId, (items) =>
          items.some((item) => item.id === message.id) ? items : [...items, message],
        );
        upsertChatPreview(message, !mine);
        if (!mine) void api.markRead(chatId).catch(() => undefined);
        return;
      }
      if (kind === "message_updated") {
        const message = data.message as Message;
        patchMessages(chatId, (items) => items.map((item) => (item.id === message.id ? message : item)));
        upsertChatPreview(message, false);
        return;
      }
      if (kind === "message_deleted") {
        const id = data.message_id as number;
        patchMessages(chatId, (items) => items.filter((item) => item.id !== id));
        refreshChats();
        return;
      }
      if (kind === "typing") {
        const who = data.user as UserBrief;
        registerTyping(chatId, {
          userId: who.id,
          name: who.display_name,
          at: data.typing ? Date.now() : 0,
        });
        return;
      }
      if (kind === "read") {
        void queryClient.invalidateQueries({ queryKey: ["readers", chatId] });
        return;
      }
      if (kind === "chat_closed") refreshChats();
    },
    [patchMessages, refreshChats, registerTyping, upsertChatPreview, queryClient],
  );

  const handlePresenceEvent = useCallback((data: Record<string, unknown>) => {
    const kind = data.kind as string;
    if (kind === "presence") {
      const userId = Number(data.user_id);
      const isUp = Boolean(data.online);
      setOnline((current) => {
        const map = new Map(current);
        if (isUp) map.set(userId, data.user as UserBrief);
        else map.delete(userId);
        return map;
      });
      return;
    }
    if (kind === "profile") {
      const userId = Number(data.user_id);
      setOnline((current) => {
        if (!current.has(userId)) return current;
        return new Map(current).set(userId, data.user as UserBrief);
      });
    }
  }, []);

  const handlePersonalEvent = useCallback(
    (data: Record<string, unknown>) => {
      const kind = data.kind as string;
      if (kind === "message") {
        const message = data.message as Message;
        const chatId = Number(data.chat_id);
        const isActive = chatId === activeChatRef.current;
        upsertChatPreview(message, !isActive);
        if (isActive) {
          // сообщение в открытом чате: показываем сразу, даже если канал ещё не подписан
          patchMessages(chatId, (items) =>
            items.some((item) => item.id === message.id) ? items : [...items, message],
          );
          void api.markRead(chatId).catch(() => undefined);
        } else if (document.visibilityState === "hidden" && message.author) {
          toast.push({ kind: "info", title: message.author.display_name, body: message.body });
        }
        return;
      }
      if (kind === "read" || kind === "chat_opened" || kind === "chat_removed") {
        if (kind === "read") {
          void queryClient.invalidateQueries({ queryKey: ["readers", String(data.chat_id)] });
        }
        refreshChats();
      }
    },
    [patchMessages, queryClient, refreshChats, toast, upsertChatPreview],
  );

  /* ------------------------------------------- viewers (кто смотрит чат) */
  const setViewersFor = useCallback((chatId: number, clients: Record<string, ClientInfo>) => {
    const ids = new Set<number>();
    for (const clientInfo of Object.values(clients)) {
      const id = Number(clientInfo.user);
      if (id) ids.add(id);
    }
    setViewers((current) => new Map(current).set(chatId, [...ids]));
  }, []);

  const addViewer = useCallback((chatId: number, clientInfo: ClientInfo) => {
    const id = Number(clientInfo.user);
    if (!id) return;
    setViewers((current) => {
      const list = current.get(chatId) ?? [];
      return list.includes(id) ? current : new Map(current).set(chatId, [...list, id]);
    });
  }, []);

  const removeViewer = useCallback((chatId: number, clientInfo: ClientInfo) => {
    const id = Number(clientInfo.user);
    if (!id) return;
    setViewers((current) =>
      new Map(current).set(chatId, (current.get(chatId) ?? []).filter((value) => value !== id)),
    );
  }, []);

  /* ------------------------------------------------------- connection */
  useEffect(() => {
    let disposed = false;
    let centrifuge: Centrifuge | null = null;

    (async () => {
      let config;
      try {
        config = await api.realtimeConfig();
      } catch {
        if (!disposed) setStatus("disconnected");
        return;
      }
      if (disposed) return;

      centrifuge = new Centrifuge(config.url, {
        token: config.token,
        getToken: async () => (await api.realtimeConfig()).token,
        minReconnectDelay: 700,
        maxReconnectDelay: 8000,
      });
      clientRef.current = centrifuge;
      if (import.meta.env.DEV) {
        (window as unknown as { __centrifuge?: Centrifuge }).__centrifuge = centrifuge;
      }

      centrifuge.on("state", (ctx) => setStatus(ctx.newState as ConnectionStatus));
      centrifuge.on("error", (ctx) => console.warn("[centrifugo]", ctx.error?.message ?? ctx.error));

      // персональный канал создаёт сам сервер (subscribe_to_user_personal_channel),
      // поэтому слушаем publication'ы на уровне клиента
      centrifuge.on("publication", (ctx) => {
        if (ctx.channel === config.personal_channel) {
          handlePersonalEvent(ctx.data as Record<string, unknown>);
        }
      });

      centrifuge.on("connected", async () => {
        dropSubscription(centrifuge!, config.presence_channel);
        const presenceSub = centrifuge!.newSubscription(config.presence_channel, {
          token: config.presence_token,
          getToken: async () => (await api.realtimeConfig()).presence_token,
        });

        presenceSub.on("subscribed", async () => {
          try {
            const result = await presenceSub.presence();
            const map = new Map<number, UserBrief>();
            for (const clientInfo of Object.values(result.clients)) {
              const brief = infoOf(clientInfo);
              if (brief.userId) map.set(brief.userId, brief as UserBrief);
            }
            map.set(meRef.current.id, {
              id: meRef.current.id,
              username: meRef.current.username,
              display_name: meRef.current.display_name,
              avatar_emoji: meRef.current.avatar_emoji,
              avatar_color: meRef.current.avatar_color,
              is_online: true,
              role: meRef.current.role,
            });
            setOnline(map);
          } catch (error) {
            console.warn("presence недоступен", error);
          }
        });
        presenceSub.on("join", (ctx) => {
          const brief = infoOf(ctx.info);
          if (brief.userId) setOnline((current) => new Map(current).set(brief.userId!, brief as UserBrief));
        });
        presenceSub.on("leave", (ctx) => {
          const id = Number(ctx.info.user);
          setOnline((current) => {
            if (!current.has(id)) return current;
            const map = new Map(current);
            map.delete(id);
            return map;
          });
        });
        presenceSub.on("publication", (ctx) => handlePresenceEvent(ctx.data as Record<string, unknown>));
        presenceSub.subscribe();

        // после реконнекта догоняем то, что пришло офлайн
        refreshChats();
        if (activeChatRef.current) {
          void queryClient.invalidateQueries({ queryKey: ["messages", activeChatRef.current] });
        }
        void api.heartbeat(true).catch(() => undefined);
      });

      centrifuge.connect();
    })();

    return () => {
      disposed = true;
      // подписки живут внутри клиента, который ниже отключается целиком
      void clientRef.current;
      centrifuge?.disconnect();
      clientRef.current = null;
      setStatus("idle");
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [user.id, attempt]);

  /* ------------------------------------------------ active chat channel */
  const setActiveChat = useCallback((chatId: number | null) => {
    activeChatRef.current = chatId;
    setActiveChatState(chatId);
  }, []);

  // Подписка живёт ровно столько, сколько открыт чат ИЛИ соединение.
  // Ключевые зависимости — status и activeChat: если канал чата открыли до
  // того, как клиент подключился, подписка создастся сама при подключении.
  useEffect(() => {
    const centrifuge = clientRef.current;
    if (!centrifuge || activeChat === null || status !== "connected") return;

    const chatId = activeChat;
    let cancelled = false;
    let sub: Subscription | null = null;

    (async () => {
      try {
        const { items } = await api.subscribeTokens([chatId]);
        if (cancelled) return;
        const item = items[0];
        if (!item) return;

        dropSubscription(centrifuge, item.channel);
        sub = centrifuge.newSubscription(item.channel, {
          token: item.token,
          getToken: async () => (await api.subscribeTokens([chatId])).items[0]?.token ?? "",
        });

        sub.on("publication", (ctx) => handleChannelEvent(chatId, ctx.data as Record<string, unknown>));
        sub.on("subscribed", async () => {
          try {
            setViewersFor(chatId, (await sub!.presence()).clients);
          } catch {
            /* presence может быть недоступна — не критично */
          }
          void api.markRead(chatId).catch(() => undefined);
        });
        sub.on("join", (ctx) => addViewer(chatId, ctx.info));
        sub.on("leave", (ctx) => removeViewer(chatId, ctx.info));
        sub.on("error", (ctx) => console.warn("[sub]", ctx.error?.message ?? ctx.error));
        sub.subscribe();
      } catch (error) {
        console.warn("не удалось подписаться на канал чата", error);
      }
    })();

    return () => {
      cancelled = true;
      if (sub) {
        sub.unsubscribe();
        centrifuge.removeSubscription(sub);
      }
    };
  }, [activeChat, status, handleChannelEvent, addViewer, removeViewer, setViewersFor]);

  /* ---------------------------------------------------------- heartbeat */
  useEffect(() => {
    const beat = () => void api.heartbeat(true).catch(() => undefined);
    beat();
    heartbeatTimer.current = window.setInterval(beat, 25000);
    const goOffline = () => {
      const base = (import.meta.env.VITE_API_URL ?? "http://127.0.0.1:8642").replace(/\/+$/, "");
      void fetch(`${base}/api/realtime/heartbeat?online=false`, {
        method: "POST",
        headers: { Authorization: `Bearer ${getToken() ?? ""}` },
        keepalive: true,
      }).catch(() => undefined);
    };
    window.addEventListener("pagehide", goOffline);
    return () => {
      if (heartbeatTimer.current) window.clearInterval(heartbeatTimer.current);
      window.removeEventListener("pagehide", goOffline);
    };
  }, []);

  /* ------------------------------------------------------------ exports */
  const value = useMemo<RealtimeValue>(
    () => ({
      status,
      online,
      isOnline: (userId: number) => online.has(userId) || userId === user.id,
      viewers,
      typing,
      setActiveChat,
      retry: () => setAttempt((value) => value + 1),
    }),
    [status, online, viewers, typing, setActiveChat, user.id],
  );

  return <RealtimeContext.Provider value={value}>{children}</RealtimeContext.Provider>;
}

export function useRealtime() {
  const context = useContext(RealtimeContext);
  if (!context) throw new Error("useRealtime вне RealtimeProvider");
  return context;
}

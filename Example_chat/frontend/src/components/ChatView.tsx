import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { ArrowDown, BellOff, Bell, Info, LogOut, Search, X } from "lucide-react";
import { api, type Chat, type Message } from "../lib/api";
import { useChat, useLoadOlder, useMessages, useReaders, useSearchMessages, useSendMessage, keys } from "../lib/queries";
import { useRealtime } from "../lib/realtime";
import { useToast } from "../lib/toast";
import { memberLabel, plural, shortName } from "../lib/format";
import { Avatar } from "./Avatar";
import { Composer } from "./Composer";
import { MessageList } from "./MessageList";
import { chatVisual } from "./Sidebar";
import { Button, EmptyState, IconButton, Input, LoadingBlock, Modal } from "./ui";
import { useQueryClient } from "@tanstack/react-query";

export function ChatView({ chatId, me }: { chatId: number; me: import("../lib/api").User }) {
  const queryClient = useQueryClient();
  const toast = useToast();
  const { typing, viewers, isOnline, setActiveChat, status } = useRealtime();

  const chatQuery = useChat(chatId);
  const messagesQuery = useMessages(chatId);
  const readersQuery = useReaders(chatId);
  const loadOlder = useLoadOlder(chatId);
  const send = useSendMessage(chatId);

  const [replyTo, setReplyTo] = useState<Message | null>(null);
  const [editing, setEditing] = useState<Message | null>(null);
  const [pendingDelete, setPendingDelete] = useState<Message | null>(null);
  const [searchOpen, setSearchOpen] = useState(false);
  const [search, setSearch] = useState("");
  const [infoOpen, setInfoOpen] = useState(false);
  const [stick, setStick] = useState(true);

  const scrollRef = useRef<HTMLDivElement>(null);
  const searchQuery = useSearchMessages(chatId, searchOpen ? search : "");

  // подписка на канал активного чата
  useEffect(() => {
    setActiveChat(chatId);
    return () => setActiveChat(null);
  }, [chatId, setActiveChat]);

  const items = messagesQuery.data?.items ?? [];
  const hasMore = messagesQuery.data?.has_more ?? false;

  // автопрокрутка вниз при новых сообщениях
  const scrollToBottom = useCallback((behavior: ScrollBehavior = "smooth") => {
    const node = scrollRef.current;
    if (!node) return;
    node.scrollTop = node.scrollHeight;
    if (behavior === "smooth") setStick(true);
  }, []);

  useLayoutEffect(() => {
    if (stick) scrollToBottom("auto");
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [chatId, items.length]);

  const onScroll = () => {
    const node = scrollRef.current;
    if (!node) return;
    const distance = node.scrollHeight - node.scrollTop - node.clientHeight;
    setStick(distance < 120);
    if (node.scrollTop < 90 && hasMore && !loadOlder.isPending && !searchOpen) {
      const previousHeight = node.scrollHeight;
      loadOlder.mutate(items[0].id, {
        onSuccess: () =>
          requestAnimationFrame(() => {
            node.scrollTop = node.scrollHeight - previousHeight;
          }),
      });
    }
  };

  // метка прочтения собеседника (для личных чатов)
  const readAt = useMemo(() => {
    if (chatQuery.data?.kind !== "dm") return 0;
    const peer = readersQuery.data?.find((reader) => reader.user_id !== me.id);
    return peer ? new Date(peer.last_read_at).getTime() : 0;
  }, [chatQuery.data?.kind, readersQuery.data, me.id]);

  const typingUsers = (typing.get(chatId) ?? []).filter((entry) => entry.userId !== me.id);
  const chatViewers = (viewers.get(chatId) ?? []).filter((id) => id !== me.id);

  const submit = async (text: string) => {
    try {
      if (editing) {
        const updated = await api.editMessage(editing.id, text);
        setEditing(null);
        queryClient.setQueryData(keys.messages(chatId), (current: { items: Message[]; has_more: boolean } | undefined) =>
          current ? { ...current, items: current.items.map((item) => (item.id === updated.id ? updated : item)) } : current,
        );
        return;
      }
      await send.mutateAsync({ body: text, reply_to_id: replyTo?.id ?? null });
      setReplyTo(null);
      requestAnimationFrame(() => scrollToBottom());
    } catch (error) {
      toast.push({ kind: "error", title: "Не отправлено", body: (error as Error).message });
    }
  };

  const confirmDelete = async () => {
    if (!pendingDelete) return;
    try {
      await api.deleteMessage(pendingDelete.id);
      queryClient.setQueryData(keys.messages(chatId), (current: { items: Message[]; has_more: boolean } | undefined) =>
        current ? { ...current, items: current.items.filter((item) => item.id !== pendingDelete.id) } : current,
      );
    } catch (error) {
      toast.push({ kind: "error", title: "Не удалено", body: (error as Error).message });
    } finally {
      setPendingDelete(null);
    }
  };

  const toggleMute = async () => {
    if (!chatQuery.data) return;
    await api.mute(chatQuery.data.id, !chatQuery.data.muted);
    queryClient.invalidateQueries({ queryKey: keys.chats });
  };

  const leave = async () => {
    if (!chatQuery.data) return;
    await api.leaveChat(chatQuery.data.id);
    queryClient.invalidateQueries({ queryKey: keys.chats });
    toast.push({ kind: "info", title: "Вы покинули чат", body: chatQuery.data.name });
    setActiveChat(null);
  };

  if (chatQuery.isLoading) return <LoadingBlock label="Открываем чат…" />;

  if (chatQuery.isError) {
    return (
      <EmptyState
        icon={<Info className="size-6" />}
        title="Чат недоступен"
        hint={(chatQuery.error as Error).message}
      />
    );
  }

  const chat = chatQuery.data as Chat;
  const visual = chatVisual(chat, me);
  const peerOnline =
    chat.kind === "dm" && isOnline(chat.members.find((member) => member.id !== me.id)?.id ?? -1);

  return (
    <section className="relative flex h-full min-w-0 flex-1 flex-col">
      {/* header */}
      <header className="glass z-10 flex items-center gap-3 border-b border-white/8 px-4 py-3">
        <Avatar
          emoji={visual.emoji}
          color={visual.color}
          size={42}
          online={chat.kind === "dm" ? peerOnline : undefined}
        />
        <div className="min-w-0 flex-1">
          <p className="flex items-center gap-2 truncate text-[15px] font-bold text-white">
            {chat.name}
            {chat.kind === "general" && (
              <span className="rounded-md bg-brand-500/20 px-1.5 py-0.5 text-[10px] font-bold text-brand-200">ОБЩИЙ</span>
            )}
          </p>
          <p className="truncate text-xs text-ink-400">
            {typingUsers.length > 0
              ? `${typingUsers.map((entry) => shortName(entry.name)).join(", ")} ${plural(typingUsers.length, "печатает", "печатают", "печатают")}…`
              : chat.kind === "dm"
                ? peerOnline
                  ? "в сети"
                  : "был(а) недавно"
                : chat.topic || memberLabel(chat, me)}
          </p>
        </div>

        {status !== "connected" && (
          <span className="hidden rounded-lg bg-amber-500/15 px-2 py-1 text-[11px] font-semibold text-amber-200 sm:block">
            переподключение
          </span>
        )}

        <IconButton label="Поиск по чату" onClick={() => setSearchOpen((open) => !open)}>
          <Search className="size-4" />
        </IconButton>
        <IconButton label={chat.muted ? "Включить уведомления" : "Отключить уведомления"} onClick={() => void toggleMute()}>
          {chat.muted ? <BellOff className="size-4" /> : <Bell className="size-4" />}
        </IconButton>
        <IconButton label="О чате" onClick={() => setInfoOpen(true)}>
          <Info className="size-4" />
        </IconButton>
        {chat.kind !== "general" && (
          <IconButton label="Покинуть чат" onClick={() => void leave()}>
            <LogOut className="size-4" />
          </IconButton>
        )}
      </header>

      {searchOpen && (
        <div className="flex items-center gap-2 border-b border-white/8 bg-ink-900/60 px-4 py-2.5 animate-slide-up">
          <Input
            autoFocus
            value={search}
            onChange={(event) => setSearch(event.target.value)}
            placeholder="Поиск сообщений в этом чате…"
            className="h-9"
          />
          <IconButton label="Закрыть поиск" onClick={() => { setSearchOpen(false); setSearch(""); }}>
            <X className="size-4" />
          </IconButton>
        </div>
      )}

      {/* лента */}
      <div
        ref={scrollRef}
        onScroll={onScroll}
        className="scroll-thin relative min-h-0 flex-1 overflow-y-auto"
      >
        {searchOpen && search.trim().length > 1 ? (
          searchQuery.isLoading ? (
            <LoadingBlock label="Ищем…" />
          ) : (searchQuery.data?.items.length ?? 0) === 0 ? (
            <EmptyState icon={<Search className="size-6" />} title="Ничего не найдено" hint="Уточните запрос." />
          ) : (
            <MessageList
              messages={searchQuery.data!.items}
              me={me}
              replyTo={null}
              readAt={readAt}
              onReply={(message) => { setSearchOpen(false); setReplyTo(message); }}
              onEdit={(message) => { setSearchOpen(false); setEditing(message); }}
              onDelete={setPendingDelete}
            />
          )
        ) : messagesQuery.isLoading ? (
          <LoadingBlock label="Загружаем сообщения…" />
        ) : items.length === 0 ? (
          <EmptyState
            icon={<span className="text-2xl">👋</span>}
            title="Пока пусто"
            hint="Напишите первое сообщение — оно мгновенно долетит до всех участников."
          />
        ) : (
          <>
            {hasMore && (
              <div className="flex justify-center py-2">
                <span className="rounded-full bg-white/6 px-3 py-1 text-[11px] text-ink-400">
                  {loadOlder.isPending ? "Загружаем…" : "Прокрутите вверх за историей"}
                </span>
              </div>
            )}
            <MessageList
              messages={items}
              me={me}
              replyTo={replyTo}
              readAt={readAt}
              onReply={setReplyTo}
              onEdit={setEditing}
              onDelete={setPendingDelete}
            />
          </>
        )}

        {!stick && (
          <button
            onClick={() => scrollToBottom()}
            className="glass sticky bottom-4 left-1/2 z-10 grid size-10 -translate-x-1/2 place-items-center rounded-full text-white shadow-xl animate-pop"
            title="К последним сообщениям"
          >
            <ArrowDown className="size-4" />
          </button>
        )}
      </div>

      {/* кто смотрит */}
      {chatViewers.length > 0 && (
        <div className="pointer-events-none absolute bottom-24 left-1/2 z-10 -translate-x-1/2">
          <span className="glass-soft rounded-full px-3 py-1 text-[11px] text-ink-200 animate-fade-in">
            👀 {chatViewers.map((id) => shortName(chat.members.find((m) => m.id === id)?.display_name ?? "гость")).join(", ")}{" "}
            {plural(chatViewers.length, "смотрит", "смотрят", "смотрят")} этот чат
          </span>
        </div>
      )}

      <Composer
        chatId={chatId}
        replyTo={replyTo}
        editing={editing}
        onCancelReply={() => setReplyTo(null)}
        onCancelEdit={() => setEditing(null)}
        onSubmit={submit}
      />

      {/* участники */}
      <Modal open={infoOpen} onClose={() => setInfoOpen(false)} title={chat.name} description={chat.topic || undefined}>
        <div className="space-y-1">
          {chat.members.map((member) => (
            <div key={member.id} className="flex items-center gap-3 rounded-xl px-2 py-2 hover:bg-white/5">
              <Avatar emoji={member.avatar_emoji} color={member.avatar_color} size={36} online={isOnline(member.id)} />
              <div className="min-w-0 flex-1">
                <p className="truncate text-sm font-semibold text-white">
                  {member.display_name}
                  {member.id === me.id && <span className="ml-1 text-xs text-ink-400">— это вы</span>}
                </p>
                <p className="truncate text-xs text-ink-400">@{member.username}</p>
              </div>
              {chat.created_by === member.id && (
                <span className="rounded-lg bg-amber-500/15 px-2 py-0.5 text-[11px] font-semibold text-amber-200">создатель</span>
              )}
            </div>
          ))}
        </div>
        <p className="mt-4 text-xs text-ink-500">
          Участников: {chat.member_count}. Сообщения хранятся в SQLite, доставку обеспечивает Centrifugo.
        </p>
      </Modal>

      {/* подтверждение удаления */}
      <Modal
        open={!!pendingDelete}
        onClose={() => setPendingDelete(null)}
        title="Удалить сообщение?"
        description={pendingDelete?.body.slice(0, 120)}
        footer={
          <>
            <Button variant="ghost" onClick={() => setPendingDelete(null)}>
              Отмена
            </Button>
            <Button variant="danger" onClick={() => void confirmDelete()}>
              Удалить
            </Button>
          </>
        }
      />
    </section>
  );
}

import { useMemo, useState } from "react";
import { useNavigate } from "react-router-dom";
import {
  BadgeCheck,
  BellOff,
  Globe,
  LogOut,
  MessageSquarePlus,
  Search,
  Settings2,
  ShieldCheck,
  Users,
  MessageCircle,
} from "lucide-react";
import { api, type Chat, type ChatKind, type User, type UserBrief } from "../lib/api";
import { useChats, useOpenDialog, useUsers } from "../lib/queries";
import { useRealtime } from "../lib/realtime";
import { hhmm, isSameDay, previewOf } from "../lib/format";
import { Avatar, AvatarStack } from "./Avatar";
import { Button, IconButton, LoadingBlock, EmptyState } from "./ui";

export function chatVisual(chat: Chat, me: User) {
  if (chat.kind === "dm") {
    const peer = chat.members.find((member) => member.id !== me.id);
    return { emoji: peer?.avatar_emoji ?? "💬", color: peer?.avatar_color ?? chat.avatar_color };
  }
  if (chat.kind === "general") return { emoji: "🌐", color: "violet" };
  return { emoji: "👥", color: chat.avatar_color };
}

const KIND_ICON: Record<ChatKind, typeof Globe> = { general: Globe, group: Users, dm: MessageCircle };

function timeLabel(chat: Chat) {
  if (!chat.last_message) return "";
  const date = new Date(chat.last_message.created_at);
  return isSameDay(date, new Date()) ? hhmm(chat.last_message.created_at) : date.toLocaleDateString("ru-RU", { day: "2-digit", month: "2-digit" });
}

/* ------------------------------------------------------------------ item */
function ChatRow({
  chat,
  me,
  active,
  online,
  onOpen,
}: {
  chat: Chat;
  me: User;
  active: boolean;
  online: boolean;
  onOpen: () => void;
}) {
  const visual = chatVisual(chat, me);
  const KindIcon = KIND_ICON[chat.kind];

  return (
    <button
      onClick={onOpen}
      className={`group relative flex w-full items-center gap-3 rounded-2xl px-2.5 py-2.5 text-left transition ${
        active ? "bg-white/10 shadow-inner shadow-black/20" : "hover:bg-white/6"
      }`}
    >
      {active && <span className="absolute top-1/2 -left-1 h-7 w-1 -translate-y-1/2 rounded-r bg-gradient-to-b from-brand-400 to-accent-400" />}
      <Avatar emoji={visual.emoji} color={visual.color} size={44} online={chat.kind === "dm" ? online : undefined} />

      <span className="min-w-0 flex-1">
        <span className="flex items-center gap-1.5">
          <span className="truncate text-[15px] font-semibold text-white">{chat.name}</span>
          {chat.kind === "general" && <KindIcon className="size-3.5 shrink-0 text-brand-300" />}
          {chat.muted && <BellOff className="size-3.5 shrink-0 text-ink-400" />}
          <span className="ml-auto shrink-0 text-[11px] text-ink-400">{timeLabel(chat)}</span>
        </span>
        <span className="mt-0.5 flex items-center gap-2">
          <span className="line-clamp-1 flex-1 text-[13px] text-ink-200/75">{previewOf(chat, me)}</span>
          {chat.unread > 0 && (
            <span
              className={`grid h-5 min-w-5 shrink-0 place-items-center rounded-full px-1.5 text-[11px] font-bold ${
                chat.muted ? "bg-ink-700 text-ink-200" : "bg-gradient-to-br from-brand-400 to-accent-500 text-white"
              }`}
            >
              {chat.unread > 99 ? "99+" : chat.unread}
            </span>
          )}
        </span>
        {chat.kind === "group" && chat.members.length > 0 && (
          <span className="mt-1 block">
            <AvatarStack users={chat.members} size={18} max={5} />
          </span>
        )}
      </span>
    </button>
  );
}

/* --------------------------------------------------------------- sidebar */
export function Sidebar({
  me,
  activeChatId,
  onOpenProfile,
  onNewGroup,
  onClosed,
}: {
  me: User;
  activeChatId: number | null;
  onOpenProfile: () => void;
  onNewGroup: () => void;
  onClosed?: () => void;
}) {
  const navigate = useNavigate();
  const [tab, setTab] = useState<"chats" | "people">("chats");
  const [query, setQuery] = useState("");
  const { status, isOnline } = useRealtime();
  const chatsQuery = useChats();
  const usersQuery = useUsers(query, tab === "people");
  const openDialog = useOpenDialog(() => undefined);

  const chats = chatsQuery.data ?? [];
  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    if (!q) return chats;
    return chats.filter((chat) => chat.name.toLowerCase().includes(q) || previewOf(chat, me).toLowerCase().includes(q));
  }, [chats, query, me]);

  const totalUnread = chats.reduce((sum, chat) => sum + chat.unread, 0);

  const openChat = (chatId: number) => {
    navigate(`/c/${chatId}`);
    onClosed?.();
  };

  const startDialog = (user: UserBrief) => {
    openDialog.mutate(user.id, {
      onSuccess: (chat) => {
        navigate(`/c/${chat.id}`);
        onClosed?.();
      },
    });
  };

  return (
    <aside className="flex h-full w-full flex-col gap-3 p-3">
      {/* brand */}
      <div className="flex items-center gap-2.5 px-1 pt-1">
        <span className="grid size-9 place-items-center rounded-xl bg-gradient-to-br from-brand-500 to-accent-500 shadow-lg shadow-brand-500/30">
          <MessageCircle className="size-5 text-white" />
        </span>
        <div className="min-w-0">
          <p className="text-gradient text-[15px] leading-tight font-extrabold">Cefira Chat</p>
          <p className="flex items-center gap-1.5 text-[11px] text-ink-400">
            <span
              className={`size-1.5 rounded-full ${
                status === "connected" ? "bg-emerald-400" : status === "connecting" ? "animate-pulse bg-amber-400" : "bg-rose-400"
              }`}
            />
            {status === "connected" ? "на связи" : status === "connecting" ? "переподключение…" : "нет соединения"}
          </p>
        </div>
        {totalUnread > 0 && (
          <span className="ml-auto rounded-full bg-white/10 px-2 py-0.5 text-[11px] font-bold text-ink-100">
            {totalUnread} новых
          </span>
        )}
      </div>

      {/* search */}
      <div className="relative">
        <Search className="pointer-events-none absolute top-1/2 left-3 size-4 -translate-y-1/2 text-ink-500" />
        <input
          value={query}
          onChange={(event) => setQuery(event.target.value)}
          placeholder={tab === "chats" ? "Поиск по чатам" : "Поиск людей"}
          className="h-10 w-full rounded-xl border border-white/10 bg-white/5 pr-3 pl-9 text-sm text-white transition placeholder:text-ink-500 focus:border-brand-400/60 focus:bg-white/8 focus:outline-none"
        />
      </div>

      {/* tabs */}
      <div className="flex gap-1 rounded-xl bg-white/5 p-1">
        {(
          [
            { id: "chats", label: "Чаты", icon: MessageCircle },
            { id: "people", label: "Люди", icon: Users },
          ] as const
        ).map((item) => (
          <button
            key={item.id}
            onClick={() => setTab(item.id)}
            className={`flex flex-1 items-center justify-center gap-1.5 rounded-lg py-1.5 text-[13px] font-semibold transition ${
              tab === item.id ? "bg-white/12 text-white shadow" : "text-ink-400 hover:text-ink-100"
            }`}
          >
            <item.icon className="size-3.5" />
            {item.label}
          </button>
        ))}
      </div>

      {/* list */}
      <div className="scroll-thin -mx-1 min-h-0 flex-1 overflow-y-auto px-1">
        {tab === "chats" ? (
          chatsQuery.isLoading ? (
            <LoadingBlock label="Загружаем чаты…" />
          ) : filtered.length === 0 ? (
            <EmptyState
              icon={<MessageSquarePlus className="size-6" />}
              title="Чатов пока нет"
              hint="Начните личный диалог во вкладке «Люди» или создайте группу."
              action={
                <Button size="sm" onClick={onNewGroup} className="mt-1">
                  <MessageSquarePlus className="size-4" /> Создать группу
                </Button>
              }
            />
          ) : (
            <div className="space-y-0.5">
              {filtered.map((chat) => (
                <ChatRow
                  key={chat.id}
                  chat={chat}
                  me={me}
                  active={chat.id === activeChatId}
                  online={chat.kind === "dm" && isOnline(chat.members.find((m) => m.id !== me.id)?.id ?? -1)}
                  onOpen={() => openChat(chat.id)}
                />
              ))}
            </div>
          )
        ) : usersQuery.isLoading ? (
          <LoadingBlock label="Ищем людей…" />
        ) : (
          <div className="space-y-0.5">
            {(usersQuery.data ?? []).map((user) => (
              <button
                key={user.id}
                onClick={() => startDialog(user)}
                className="flex w-full items-center gap-3 rounded-2xl px-2.5 py-2.5 text-left transition hover:bg-white/6"
              >
                <Avatar emoji={user.avatar_emoji} color={user.avatar_color} size={40} online={isOnline(user.id)} />
                <span className="min-w-0 flex-1">
                  <span className="flex items-center gap-1.5">
                    <span className="truncate text-[15px] font-semibold text-white">{user.display_name}</span>
                    {user.role === "admin" && <ShieldCheck className="size-3.5 shrink-0 text-amber-300" />}
                  </span>
                  <span className="block truncate text-[13px] text-ink-400">
                    @{user.username}
                    {isOnline(user.id) ? " · в сети" : ""}
                  </span>
                </span>
                <MessageSquarePlus className="size-4 shrink-0 text-ink-500" />
              </button>
            ))}
            {(usersQuery.data ?? []).length === 0 && (
              <EmptyState icon={<Users className="size-6" />} title="Никого не нашлось" hint="Попробуйте другой запрос." />
            )}
          </div>
        )}
      </div>

      {/* profile */}
      <div className="glass-soft flex items-center gap-2.5 rounded-2xl p-2">
        <Avatar emoji={me.avatar_emoji} color={me.avatar_color} size={38} online={isOnline(me.id)} />
        <div className="min-w-0 flex-1">
          <p className="flex items-center gap-1 truncate text-sm font-semibold text-white">
            {me.display_name}
            {me.role === "admin" && <BadgeCheck className="size-3.5 shrink-0 text-amber-300" />}
          </p>
          <p className="truncate text-[11px] text-ink-400">{me.status_text || `@${me.username}`}</p>
        </div>
        {me.role === "admin" && (
          <IconButton label="Админка" onClick={() => navigate("/admin")}>
            <ShieldCheck className="size-4" />
          </IconButton>
        )}
        <IconButton label="Профиль и настройки" onClick={onOpenProfile}>
          <Settings2 className="size-4" />
        </IconButton>
        <IconButton
          label="Выйти"
          onClick={() => {
            void api.logout().finally(() => {
              navigate("/login");
              window.location.reload();
            });
          }}
        >
          <LogOut className="size-4" />
        </IconButton>
      </div>
    </aside>
  );
}

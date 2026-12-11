import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Search, ShieldAlert, Trash2 } from "lucide-react";
import { api } from "../../lib/api";
import { useToast } from "../../lib/toast";
import { dateTime } from "../../lib/format";
import { Avatar } from "../../components/Avatar";
import { Badge, Button, Input, LoadingBlock, Modal } from "../../components/ui";

export function MessagesPage() {
  const toast = useToast();
  const client = useQueryClient();
  const [query, setQuery] = useState("");
  const [chatId, setChatId] = useState<number | "">("");
  const [confirm, setConfirm] = useState<number | null>(null);

  const chats = useQuery({ queryKey: ["admin", "chats"], queryFn: api.admin.chats });
  const messages = useQuery({
    queryKey: ["admin", "messages", chatId, query],
    queryFn: () => api.admin.messages({ chat_id: chatId === "" ? undefined : chatId, q: query, limit: 80 }),
  });

  const remove = useMutation({
    mutationFn: (id: number) => api.admin.deleteMessage(id),
    onSuccess: () => {
      toast.push({ kind: "success", title: "Сообщение удалено", body: "Участники увидят это мгновенно." });
      setConfirm(null);
      client.invalidateQueries({ queryKey: ["admin", "messages"] });
    },
    onError: (error: Error) => toast.push({ kind: "error", title: "Не удалилось", body: error.message }),
  });

  return (
    <div className="space-y-4">
      <div>
        <h2 className="text-xl font-extrabold text-white">Модерация сообщений</h2>
        <p className="text-sm text-ink-400">Поиск по всей переписке. Удаление мягкое: сообщение скрывается у всех, но строка остаётся в базе.</p>
      </div>

      <div className="flex flex-wrap gap-2">
        <div className="relative min-w-56 flex-1">
          <Search className="pointer-events-none absolute top-1/2 left-3 size-4 -translate-y-1/2 text-ink-500" />
          <Input
            value={query}
            onChange={(event) => setQuery(event.target.value)}
            placeholder="Текст сообщения, эмодзи, ссылка…"
            className="h-10 pl-9"
          />
        </div>
        <select
          value={chatId}
          onChange={(event) => setChatId(event.target.value === "" ? "" : Number(event.target.value))}
          className="h-10 rounded-xl border border-white/10 bg-ink-800 px-3 text-sm text-white focus:border-brand-400/60 focus:outline-none"
        >
          <option value="">Все чаты</option>
          {(chats.data ?? []).map((chat) => (
            <option key={chat.id} value={chat.id}>
              {chat.name}
            </option>
          ))}
        </select>
      </div>

      {messages.isLoading ? (
        <LoadingBlock label="Ищем сообщения…" />
      ) : (
        <div className="space-y-1.5">
          {(messages.data ?? []).map((message) => {
            const chat = (chats.data ?? []).find((item) => item.id === message.chat_id);
            return (
              <div key={message.id} className="glass-soft flex items-start gap-3 rounded-2xl p-3">
                <Avatar emoji={message.author?.avatar_emoji} color={message.author?.avatar_color} size={36} />
                <div className="min-w-0 flex-1">
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="text-[13px] font-bold text-white">{message.author?.display_name ?? "Удалённый автор"}</span>
                    <Badge tone={chat?.kind === "general" ? "brand" : "neutral"}>{chat?.name ?? `чат ${message.chat_id}`}</Badge>
                    <span className="text-[11px] text-ink-500">{dateTime(message.created_at)}</span>
                    {message.kind === "system" && <Badge tone="warn">система</Badge>}
                  </div>
                  <p className="mt-1 text-[14px] break-words whitespace-pre-wrap text-ink-100">{message.body}</p>
                </div>
                <Button size="sm" variant="ghost" title="Удалить сообщение" onClick={() => setConfirm(message.id)}>
                  <Trash2 className="size-4 text-rose-300" />
                </Button>
              </div>
            );
          })}
          {(messages.data ?? []).length === 0 && (
            <div className="flex flex-col items-center gap-2 py-16 text-center">
              <ShieldAlert className="size-6 text-ink-400" />
              <p className="text-sm text-ink-400">Ничего не найдено — попробуйте другой запрос.</p>
            </div>
          )}
        </div>
      )}

      <Modal
        open={confirm !== null}
        onClose={() => setConfirm(null)}
        title="Удалить сообщение?"
        description="Оно исчезнет у всех участников в реальном времени."
        footer={
          <>
            <Button variant="ghost" onClick={() => setConfirm(null)}>
              Отмена
            </Button>
            <Button variant="danger" loading={remove.isPending} onClick={() => confirm !== null && remove.mutate(confirm)}>
              Удалить
            </Button>
          </>
        }
      />
    </div>
  );
}

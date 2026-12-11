import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Eye, EyeOff, Trash2 } from "lucide-react";
import { api, type Chat } from "../../lib/api";
import { useToast } from "../../lib/toast";
import { dateTime, plural } from "../../lib/format";
import { Avatar, AvatarStack } from "../../components/Avatar";
import { Badge, Button, LoadingBlock, Modal } from "../../components/ui";

export function ChatsPage() {
  const toast = useToast();
  const client = useQueryClient();
  const [confirm, setConfirm] = useState<Chat | null>(null);

  const chats = useQuery({ queryKey: ["admin", "chats"], queryFn: api.admin.chats });

  const patch = useMutation({
    mutationFn: ({ id, is_active }: { id: number; is_active: boolean }) =>
      api.admin.patchChat(id, { is_active }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["admin"] }),
    onError: (error: Error) => toast.push({ kind: "error", title: "Не изменилось", body: error.message }),
  });

  const remove = useMutation({
    mutationFn: (id: number) => api.admin.deleteChat(id),
    onSuccess: () => {
      toast.push({ kind: "success", title: "Чат удалён" });
      setConfirm(null);
      client.invalidateQueries({ queryKey: ["admin"] });
    },
    onError: (error: Error) => toast.push({ kind: "error", title: "Не удалилось", body: error.message }),
  });

  if (chats.isLoading) return <LoadingBlock label="Загружаем чаты…" />;

  const KIND_LABEL: Record<string, string> = { general: "общий", group: "группа", dm: "личный" };

  return (
    <div className="space-y-4">
      <div>
        <h2 className="text-xl font-extrabold text-white">Чаты</h2>
        <p className="text-sm text-ink-400">
          Отключение делает чат невидимым для участников, но сохраняет историю. Общий чат отключить нельзя.
        </p>
      </div>

      <div className="overflow-x-auto">
        <table className="w-full min-w-[48rem] border-separate border-spacing-y-1.5 text-left">
          <thead>
            <tr className="text-[11px] tracking-wide text-ink-400 uppercase">
              <th className="px-3 py-2 font-semibold">Чат</th>
              <th className="px-3 py-2 font-semibold">Тип</th>
              <th className="px-3 py-2 font-semibold">Участники</th>
              <th className="px-3 py-2 font-semibold">Последнее сообщение</th>
              <th className="px-3 py-2 text-right font-semibold">Действия</th>
            </tr>
          </thead>
          <tbody>
            {(chats.data ?? []).map((chat) => (
              <tr key={chat.id} className="glass-soft">
                <td className="rounded-l-xl px-3 py-2.5">
                  <div className="flex items-center gap-3">
                    <Avatar emoji={chat.kind === "general" ? "🌐" : chat.kind === "dm" ? "💬" : "👥"} color={chat.avatar_color} size={36} />
                    <div className="min-w-0">
                      <p className="truncate text-sm font-semibold text-white">{chat.name}</p>
                      <p className="truncate text-[11px] text-ink-400">
                        {chat.topic || `канал ${chat.channel}`}
                      </p>
                    </div>
                  </div>
                </td>
                <td className="px-3 py-2.5">
                  <Badge tone={chat.kind === "general" ? "brand" : "neutral"}>{KIND_LABEL[chat.kind] ?? chat.kind}</Badge>
                </td>
                <td className="px-3 py-2.5">
                  <div className="flex items-center gap-2">
                    <AvatarStack users={chat.members} size={20} max={5} />
                    <span className="text-[11px] text-ink-400">
                      {chat.member_count} {plural(chat.member_count, "чел.", "чел.", "чел.")}
                    </span>
                  </div>
                </td>
                <td className="px-3 py-2.5 text-[12px] text-ink-400">
                  {chat.last_message ? (
                    <span className="line-clamp-1 max-w-64">
                      {chat.last_message.body}
                      <span className="ml-1 whitespace-nowrap text-ink-500">· {dateTime(chat.last_message.created_at)}</span>
                    </span>
                  ) : (
                    "—"
                  )}
                </td>
                <td className="rounded-r-xl px-3 py-2.5">
                  <div className="flex justify-end gap-1">
                    <Button
                      size="sm"
                      variant="ghost"
                      disabled={chat.kind === "general"}
                      title={chat.is_active ? "Отключить чат" : "Включить чат"}
                      onClick={() => patch.mutate({ id: chat.id, is_active: !chat.is_active })}
                    >
                      {chat.is_active ? <EyeOff className="size-3.5 text-amber-300" /> : <Eye className="size-3.5 text-emerald-300" />}
                    </Button>
                    <Button
                      size="sm"
                      variant="ghost"
                      disabled={chat.kind === "general"}
                      title="Удалить чат"
                      onClick={() => setConfirm(chat)}
                    >
                      <Trash2 className="size-3.5 text-rose-300" />
                    </Button>
                  </div>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      <Modal
        open={!!confirm}
        onClose={() => setConfirm(null)}
        title="Удалить чат?"
        description={`«${confirm?.name ?? ""}» и вся переписка будут удалены безвозвратно.`}
        footer={
          <>
            <Button variant="ghost" onClick={() => setConfirm(null)}>
              Отмена
            </Button>
            <Button variant="danger" loading={remove.isPending} onClick={() => remove.mutate(confirm!.id)}>
              Удалить
            </Button>
          </>
        }
      />
    </div>
  );
}

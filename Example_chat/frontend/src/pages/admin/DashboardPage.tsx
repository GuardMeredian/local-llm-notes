import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Activity, Megaphone, MessageSquare, Send, ShieldCheck, Users, Wifi } from "lucide-react";
import { api } from "../../lib/api";
import { useToast } from "../../lib/toast";
import { plural } from "../../lib/format";
import { Button, Field, LoadingBlock, Modal } from "../../components/ui";

function Card({
  icon: Icon,
  label,
  value,
  hint,
  tone,
}: {
  icon: typeof Users;
  label: string;
  value: number | string;
  hint?: string;
  tone: string;
}) {
  return (
    <div className="glass-soft animate-slide-up rounded-2xl p-4">
      <div className="flex items-center justify-between">
        <span className="text-xs font-semibold tracking-wide text-ink-400 uppercase">{label}</span>
        <span className={`grid size-8 place-items-center rounded-xl ${tone}`}>
          <Icon className="size-4" />
        </span>
      </div>
      <p className="mt-2 text-3xl font-extrabold text-white tabular-nums">{value}</p>
      {hint && <p className="mt-1 text-[11px] text-ink-500">{hint}</p>}
    </div>
  );
}

export function DashboardPage() {
  const toast = useToast();
  const queryClient = useQueryClient();
  const [broadcastOpen, setBroadcastOpen] = useState(false);
  const [text, setText] = useState("");

  const stats = useQuery({
    queryKey: ["admin", "stats"],
    queryFn: api.admin.stats,
    refetchInterval: 10_000,
  });

  const chats = useQuery({ queryKey: ["admin", "chats"], queryFn: api.admin.chats });

  const broadcast = useMutation({
    mutationFn: () => api.admin.broadcast(text.trim()),
    onSuccess: () => {
      toast.push({ kind: "success", title: "Объявление отправлено в Общий чат" });
      setBroadcastOpen(false);
      setText("");
      queryClient.invalidateQueries({ queryKey: ["admin"] });
    },
    onError: (error: Error) => toast.push({ kind: "error", title: "Не отправлено", body: error.message }),
  });

  if (stats.isLoading) return <LoadingBlock label="Собираем статистику…" />;
  const data = stats.data;
  if (!data) return null;

  const max = Math.max(1, ...data.top_chats.map((chat) => chat.messages));

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="text-xl font-extrabold text-white">Обзор системы</h2>
          <p className="text-sm text-ink-400">Метрики обновляются каждые 10 секунд.</p>
        </div>
        <Button onClick={() => setBroadcastOpen(true)}>
          <Megaphone className="size-4" /> Объявление в Общий чат
        </Button>
      </div>

      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
        <Card
          icon={Users}
          label="Пользователи"
          value={data.users_total}
          hint={`${data.users_online} ${plural(data.users_online, "в сети", "в сети", "в сети")} по последнему heartbeat`}
          tone="bg-brand-500/18 text-brand-300"
        />
        <Card
          icon={MessageSquare}
          label="Сообщения"
          value={data.messages_total}
          hint={`сегодня: ${data.messages_today}`}
          tone="bg-emerald-500/18 text-emerald-300"
        />
        <Card
          icon={ShieldCheck}
          label="Чаты"
          value={data.chats_total}
          hint="общий, группы и личные диалоги"
          tone="bg-fuchsia-500/18 text-fuchsia-300"
        />
        <Card
          icon={Wifi}
          label="WebSocket-соединения"
          value={data.connections}
          hint="активные подключения Centrifugo"
          tone="bg-cyan-500/18 text-cyan-300"
        />
        <Card
          icon={Activity}
          label="Активность сегодня"
          value={`${data.messages_today}`}
          hint="новых сообщений за сутки"
          tone="bg-amber-500/18 text-amber-300"
        />
        <Card
          icon={Users}
          label="Онлайн в реальном времени"
          value={data.users_online}
          hint="по данным presence-канала"
          tone="bg-rose-500/18 text-rose-300"
        />
      </div>

      <section className="glass-soft rounded-2xl p-5">
        <h3 className="mb-4 text-sm font-bold text-white">Самые активные чаты</h3>
        <div className="space-y-3">
          {data.top_chats.map((chat) => (
            <div key={chat.id} className="flex items-center gap-3">
              <span className="w-40 shrink-0 truncate text-[13px] text-ink-200">{chat.name}</span>
              <span className="h-2.5 flex-1 overflow-hidden rounded-full bg-white/6">
                <span
                  className="block h-full rounded-full bg-gradient-to-r from-brand-500 to-accent-500 transition-all"
                  style={{ width: `${Math.max(4, (chat.messages / max) * 100)}%` }}
                />
              </span>
              <span className="w-12 shrink-0 text-right text-[13px] font-bold text-white tabular-nums">{chat.messages}</span>
            </div>
          ))}
          {data.top_chats.length === 0 && <p className="text-sm text-ink-400">Сообщений пока нет.</p>}
        </div>
      </section>

      <section className="glass-soft rounded-2xl p-5">
        <h3 className="mb-3 text-sm font-bold text-white">Все чаты</h3>
        <div className="grid gap-2 sm:grid-cols-2 xl:grid-cols-3">
          {(chats.data ?? []).map((chat) => (
            <div key={chat.id} className="flex items-center justify-between rounded-xl bg-white/4 px-3 py-2">
              <span className="min-w-0">
                <span className="block truncate text-[13px] font-semibold text-white">{chat.name}</span>
                <span className="block text-[11px] text-ink-400">
                  {chat.kind} · {chat.member_count} {plural(chat.member_count, "участник", "участника", "участников")}
                </span>
              </span>
              {chat.unread > 0 && <span className="text-[11px] text-ink-400">{chat.unread} непрочит.</span>}
            </div>
          ))}
        </div>
      </section>

      <Modal
        open={broadcastOpen}
        onClose={() => setBroadcastOpen(false)}
        title="Объявление от администрации"
        description="Появится в Общем чате с иконкой 📣 от вашего имени."
        footer={
          <>
            <Button variant="ghost" onClick={() => setBroadcastOpen(false)}>
              Отмена
            </Button>
            <Button onClick={() => broadcast.mutate()} loading={broadcast.isPending} disabled={!text.trim()}>
              <Send className="size-4" /> Отправить
            </Button>
          </>
        }
      >
        <Field label="Текст">
          <textarea
            autoFocus
            value={text}
            onChange={(event) => setText(event.target.value)}
            rows={4}
            maxLength={2000}
            placeholder="Например: сегодня в 20:00 плановые работы, чат может на минуту отключиться 🙏"
            className="w-full resize-none rounded-xl border border-white/10 bg-white/5 p-3 text-[15px] text-white placeholder:text-ink-500 focus:border-brand-400/60 focus:outline-none"
          />
        </Field>
      </Modal>
    </div>
  );
}

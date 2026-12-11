import { useState } from "react";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { Ban, KeyRound, ShieldCheck, Trash2, UserCheck } from "lucide-react";
import { api, type Role, type User } from "../../lib/api";
import { useRealtime } from "../../lib/realtime";
import { useToast } from "../../lib/toast";
import { lastSeen } from "../../lib/format";
import { Avatar } from "../../components/Avatar";
import { Badge, Button, Input, LoadingBlock, Modal } from "../../components/ui";

export function UsersPage({ me }: { me: User }) {
  const toast = useToast();
  const client = useQueryClient();
  const { isOnline } = useRealtime();
  const [query, setQuery] = useState("");
  const [resetFor, setResetFor] = useState<User | null>(null);
  const [newPassword, setNewPassword] = useState("");
  const [confirmDelete, setConfirmDelete] = useState<User | null>(null);

  const users = useQuery({
    queryKey: ["admin", "users", query],
    queryFn: () => api.admin.users(query),
  });

  const invalidate = () => client.invalidateQueries({ queryKey: ["admin"] });

  const patch = useMutation({
    mutationFn: ({ id, data }: { id: number; data: { role?: Role; is_active?: boolean } }) =>
      api.admin.patchUser(id, data),
    onSuccess: () => invalidate(),
    onError: (error: Error) => toast.push({ kind: "error", title: "Не получилось", body: error.message }),
  });

  const resetPassword = useMutation({
    mutationFn: ({ id, password }: { id: number; password: string }) =>
      api.admin.patchUser(id, { password }),
    onSuccess: () => {
      toast.push({ kind: "success", title: "Пароль обновлён" });
      setResetFor(null);
      setNewPassword("");
    },
    onError: (error: Error) => toast.push({ kind: "error", title: "Не обновилось", body: error.message }),
  });

  const remove = useMutation({
    mutationFn: (id: number) => api.admin.deleteUser(id),
    onSuccess: () => {
      toast.push({ kind: "success", title: "Пользователь удалён" });
      setConfirmDelete(null);
      invalidate();
    },
    onError: (error: Error) => toast.push({ kind: "error", title: "Не удалилось", body: error.message }),
  });

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h2 className="text-xl font-extrabold text-white">Пользователи</h2>
          <p className="text-sm text-ink-400">Блокировка мгновенно снимает сессию: API отвечает 403, а WebSocket закрывается.</p>
        </div>
        <div className="w-full sm:w-72">
          <Input value={query} onChange={(event) => setQuery(event.target.value)} placeholder="Поиск по имени или логину" className="h-10" />
        </div>
      </div>

      {users.isLoading ? (
        <LoadingBlock label="Ищем пользователей…" />
      ) : (
        <div className="overflow-x-auto">
          <table className="w-full min-w-[46rem] border-separate border-spacing-y-1.5 text-left">
            <thead>
              <tr className="text-[11px] tracking-wide text-ink-400 uppercase">
                <th className="px-3 py-2 font-semibold">Пользователь</th>
                <th className="px-3 py-2 font-semibold">Статус</th>
                <th className="px-3 py-2 font-semibold">Активность</th>
                <th className="px-3 py-2 text-right font-semibold">Действия</th>
              </tr>
            </thead>
            <tbody>
              {(users.data ?? []).map((user) => (
                <tr key={user.id} className="glass-soft">
                  <td className="rounded-l-xl px-3 py-2.5">
                    <div className="flex items-center gap-3">
                      <Avatar emoji={user.avatar_emoji} color={user.avatar_color} size={38} online={isOnline(user.id)} />
                      <div className="min-w-0">
                        <p className="flex items-center gap-1.5 truncate text-sm font-semibold text-white">
                          {user.display_name}
                          {user.id === me.id && <span className="text-[11px] text-ink-500">(вы)</span>}
                        </p>
                        <p className="truncate text-[11px] text-ink-400">
                          @{user.username} · id {user.id}
                        </p>
                      </div>
                    </div>
                  </td>
                  <td className="px-3 py-2.5">
                    <div className="flex flex-wrap gap-1.5">
                      {user.role === "admin" ? (
                        <Badge tone="warn">
                          <ShieldCheck className="size-3" /> админ
                        </Badge>
                      ) : (
                        <Badge>участник</Badge>
                      )}
                      {user.is_active ? <Badge tone="success">активен</Badge> : <Badge tone="danger">заблокирован</Badge>}
                    </div>
                  </td>
                  <td className="px-3 py-2.5 text-[12px] text-ink-400">
                    {isOnline(user.id) ? <span className="text-emerald-300">в сети</span> : lastSeen(user.last_seen_at)}
                  </td>
                  <td className="rounded-r-xl px-3 py-2.5">
                    <div className="flex justify-end gap-1">
                      <Button
                        size="sm"
                        variant="ghost"
                        onClick={() => patch.mutate({ id: user.id, data: { role: user.role === "admin" ? "user" : "admin" } })}
                        disabled={user.id === me.id}
                        title={user.role === "admin" ? "Понизить до участника" : "Назначить админом"}
                      >
                        <ShieldCheck className="size-3.5" />
                      </Button>
                      <Button
                        size="sm"
                        variant="ghost"
                        onClick={() => setResetFor(user)}
                        title="Сбросить пароль"
                      >
                        <KeyRound className="size-3.5" />
                      </Button>
                      {user.is_active ? (
                        <Button
                          size="sm"
                          variant="ghost"
                          onClick={() => patch.mutate({ id: user.id, data: { is_active: false } })}
                          disabled={user.id === me.id}
                          title="Заблокировать"
                        >
                          <Ban className="size-3.5 text-rose-300" />
                        </Button>
                      ) : (
                        <Button
                          size="sm"
                          variant="ghost"
                          onClick={() => patch.mutate({ id: user.id, data: { is_active: true } })}
                          title="Разблокировать"
                        >
                          <UserCheck className="size-3.5 text-emerald-300" />
                        </Button>
                      )}
                      <Button
                        size="sm"
                        variant="ghost"
                        onClick={() => setConfirmDelete(user)}
                        disabled={user.id === me.id}
                        title="Удалить"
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
      )}

      <Modal
        open={!!resetFor}
        onClose={() => setResetFor(null)}
        title={`Новый пароль для ${resetFor?.display_name ?? ""}`}
        description="Пользователь войдёт с новым паролем; старый перестанет работать сразу."
        footer={
          <>
            <Button variant="ghost" onClick={() => setResetFor(null)}>
              Отмена
            </Button>
            <Button
              disabled={newPassword.length < 6}
              loading={resetPassword.isPending}
              onClick={() => resetPassword.mutate({ id: resetFor!.id, password: newPassword })}
            >
              Сохранить
            </Button>
          </>
        }
      >
        <Input
          autoFocus
          value={newPassword}
          onChange={(event) => setNewPassword(event.target.value)}
          placeholder="Минимум 6 символов"
        />
      </Modal>

      <Modal
        open={!!confirmDelete}
        onClose={() => setConfirmDelete(null)}
        title="Удалить пользователя?"
        description={`${confirmDelete?.display_name ?? ""} покинет все чаты, его сообщения станут помечены как удалённые.`}
        footer={
          <>
            <Button variant="ghost" onClick={() => setConfirmDelete(null)}>
              Отмена
            </Button>
            <Button variant="danger" onClick={() => remove.mutate(confirmDelete!.id)} loading={remove.isPending}>
              Удалить
            </Button>
          </>
        }
      />
    </div>
  );
}

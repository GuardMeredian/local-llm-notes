import { useMemo, useState } from "react";
import { Check, Users } from "lucide-react";
import type { User } from "../lib/api";
import { useCreateChat, useUsers } from "../lib/queries";
import { useToast } from "../lib/toast";
import { COLOR_KEYS, colorOf } from "../lib/format";
import { Avatar } from "./Avatar";
import { Button, Field, Input, Modal, Spinner } from "./ui";

export function NewGroupModal({
  open,
  onClose,
  me,
}: {
  open: boolean;
  onClose: () => void;
  me: User;
}) {
  const toast = useToast();
  const [name, setName] = useState("");
  const [topic, setTopic] = useState("");
  const [color, setColor] = useState("sky");
  const [selected, setSelected] = useState<number[]>([]);
  const [query, setQuery] = useState("");
  const usersQuery = useUsers(query, open);

  const create = useCreateChat((chat) => {
    toast.push({ kind: "success", title: "Группа создана", body: chat.name });
    onClose();
    setName("");
    setTopic("");
    setSelected([]);
  });

  const candidates = useMemo(
    () => (usersQuery.data ?? []).filter((user) => user.id !== me.id),
    [usersQuery.data, me.id],
  );

  const toggle = (userId: number) =>
    setSelected((current) =>
      current.includes(userId) ? current.filter((value) => value !== userId) : [...current, userId],
    );

  const submit = () => {
    if (name.trim().length < 2) {
      toast.push({ kind: "error", title: "Название слишком короткое" });
      return;
    }
    create.mutate({ name: name.trim(), topic: topic.trim(), member_ids: selected });
  };

  return (
    <Modal
      open={open}
      onClose={onClose}
      title="Новая группа"
      description="Соберите команду — чат появится у всех участников сразу."
      footer={
        <>
          <Button variant="ghost" onClick={onClose}>
            Отмена
          </Button>
          <Button onClick={submit} loading={create.isPending}>
            <Users className="size-4" /> Создать
          </Button>
        </>
      }
    >
      <div className="space-y-4">
        <Field label="Название">
          <Input value={name} onChange={(event) => setName(event.target.value)} placeholder="Например: Релиз 2.0" maxLength={64} />
        </Field>
        <Field label="Тема">
          <Input value={topic} onChange={(event) => setTopic(event.target.value)} placeholder="О чём этот чат" maxLength={140} />
        </Field>

        <Field label="Цвет">
          <div className="flex flex-wrap gap-2">
            {COLOR_KEYS.map((key) => (
              <button
                key={key}
                onClick={() => setColor(key)}
                className={`size-8 rounded-xl transition ${color === key ? "scale-110 ring-2 ring-white/70" : "hover:scale-105"}`}
                style={{ background: `linear-gradient(135deg, ${colorOf(key).from}, ${colorOf(key).to})` }}
              />
            ))}
          </div>
        </Field>

        <Field label={`Участники · выбрано ${selected.length}`}>
          <Input value={query} onChange={(event) => setQuery(event.target.value)} placeholder="Поиск по имени или логину" className="h-10" />
          <div className="scroll-thin mt-2 max-h-56 space-y-0.5 overflow-y-auto rounded-2xl border border-white/8 bg-white/4 p-1">
            {usersQuery.isLoading ? (
              <div className="grid h-24 place-items-center">
                <Spinner />
              </div>
            ) : (
              candidates.map((user) => {
                const on = selected.includes(user.id);
                return (
                  <button
                    key={user.id}
                    onClick={() => toggle(user.id)}
                    className={`flex w-full items-center gap-2.5 rounded-xl px-2 py-2 text-left transition ${
                      on ? "bg-brand-500/20" : "hover:bg-white/6"
                    }`}
                  >
                    <Avatar emoji={user.avatar_emoji} color={user.avatar_color} size={32} online={user.is_online} />
                    <span className="min-w-0 flex-1">
                      <span className="block truncate text-sm font-semibold text-white">{user.display_name}</span>
                      <span className="block truncate text-[11px] text-ink-400">@{user.username}</span>
                    </span>
                    <span
                      className={`grid size-5 place-items-center rounded-md border ${
                        on ? "border-brand-400 bg-brand-500 text-white" : "border-white/20"
                      }`}
                    >
                      {on && <Check className="size-3" />}
                    </span>
                  </button>
                );
              })
            )}
          </div>
        </Field>
      </div>
    </Modal>
  );
}

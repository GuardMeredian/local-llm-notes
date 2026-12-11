import { useEffect, useState } from "react";
import { Save } from "lucide-react";
import { api, type User } from "../lib/api";
import { useAuth } from "../lib/auth";
import { useToast } from "../lib/toast";
import { COLOR_KEYS, colorOf } from "../lib/format";
import { Avatar } from "./Avatar";
import { Button, Field, Input, Modal } from "./ui";

const EMOJI_CHOICES = ["🙂", "🚀", "🎨", "🎧", "🌸", "🦊", "🐼", "👑", "🧑‍💻", "⚡", "🔥", "🌊", "🍀", "🎯", "🦄", "🐱"];

export function ProfileModal({ open, onClose, me }: { open: boolean; onClose: () => void; me: User }) {
  const { patchUser } = useAuth();
  const toast = useToast();

  const [displayName, setDisplayName] = useState(me.display_name);
  const [status, setStatus] = useState(me.status_text);
  const [bio, setBio] = useState(me.bio);
  const [emoji, setEmoji] = useState(me.avatar_emoji);
  const [color, setColor] = useState(me.avatar_color);
  const [saving, setSaving] = useState(false);

  // подтягиваем актуальные значения при каждом открытии
  useEffect(() => {
    if (!open) return;
    setDisplayName(me.display_name);
    setStatus(me.status_text);
    setBio(me.bio);
    setEmoji(me.avatar_emoji);
    setColor(me.avatar_color);
  }, [open, me]);

  const save = async () => {
    setSaving(true);
    try {
      const updated = await api.updateProfile({
        display_name: displayName.trim() || me.display_name,
        status_text: status.trim(),
        bio: bio.trim(),
        avatar_emoji: emoji,
        avatar_color: color,
      });
      patchUser(updated);
      toast.push({ kind: "success", title: "Профиль обновлён" });
      onClose();
    } catch (error) {
      toast.push({ kind: "error", title: "Не сохранилось", body: (error as Error).message });
    } finally {
      setSaving(false);
    }
  };

  return (
    <Modal
      open={open}
      onClose={onClose}
      title="Профиль"
      description="Аватар-эмодзи, статус и пара слов о себе."
      footer={
        <>
          <Button variant="ghost" onClick={onClose}>
            Отмена
          </Button>
          <Button onClick={() => void save()} loading={saving}>
            <Save className="size-4" /> Сохранить
          </Button>
        </>
      }
    >
      <div className="space-y-4">
        <div className="flex items-center gap-4 rounded-2xl bg-white/5 p-4">
          <Avatar emoji={emoji} color={color} size={64} ring />
          <div className="min-w-0">
            <p className="truncate font-bold text-white">{displayName || me.display_name}</p>
            <p className="truncate text-xs text-ink-400">@{me.username}</p>
            <p className="mt-1 text-[11px] text-ink-500">{me.role === "admin" ? "администратор" : "участник"}</p>
          </div>
        </div>

        <Field label="Отображаемое имя">
          <Input value={displayName} onChange={(event) => setDisplayName(event.target.value)} maxLength={64} />
        </Field>

        <Field label="Статус">
          <Input value={status} onChange={(event) => setStatus(event.target.value)} placeholder="на связи 🚀" maxLength={80} />
        </Field>

        <Field label="О себе">
          <Input value={bio} onChange={(event) => setBio(event.target.value)} placeholder="Пара слов о вас" maxLength={140} />
        </Field>

        <Field label="Аватар">
          <div className="flex flex-wrap gap-1.5">
            {EMOJI_CHOICES.map((candidate) => (
              <button
                key={candidate}
                onClick={() => setEmoji(candidate)}
                className={`grid size-10 place-items-center rounded-xl text-xl transition ${
                  emoji === candidate ? "bg-brand-500/30 ring-1 ring-brand-400" : "bg-white/5 hover:bg-white/12"
                }`}
              >
                {candidate}
              </button>
            ))}
          </div>
        </Field>

        <Field label="Цвет">
          <div className="flex flex-wrap gap-2">
            {COLOR_KEYS.map((key) => (
              <button
                key={key}
                onClick={() => setColor(key)}
                className={`size-8 rounded-xl transition ${color === key ? "scale-110 ring-2 ring-white/70" : "hover:scale-105"}`}
                style={{ background: `linear-gradient(135deg, ${colorOf(key).from}, ${colorOf(key).to})` }}
                title={key}
              />
            ))}
          </div>
        </Field>
      </div>
    </Modal>
  );
}

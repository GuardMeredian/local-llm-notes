import type { Chat, User, UserBrief } from "./api";

/** Палитра avatars: цвет приходит с бэкенда строкой ("violet", "sky", ...). */
export const PALETTE: Record<string, { from: string; to: string; ring: string }> = {
  violet: { from: "#8b5cf6", to: "#6366f1", ring: "rgba(139,92,246,.45)" },
  indigo: { from: "#6366f1", to: "#3b82f6", ring: "rgba(99,102,241,.45)" },
  sky: { from: "#38bdf8", to: "#2563eb", ring: "rgba(56,189,248,.45)" },
  cyan: { from: "#22d3ee", to: "#0891b2", ring: "rgba(34,211,238,.45)" },
  emerald: { from: "#34d399", to: "#059669", ring: "rgba(52,211,153,.45)" },
  lime: { from: "#a3e635", to: "#65a30d", ring: "rgba(163,230,53,.45)" },
  amber: { from: "#fbbf24", to: "#f97316", ring: "rgba(251,191,36,.45)" },
  rose: { from: "#fb7185", to: "#e11d48", ring: "rgba(251,113,133,.45)" },
  fuchsia: { from: "#e879f9", to: "#c026d3", ring: "rgba(232,121,249,.45)" },
};

export const COLOR_KEYS = Object.keys(PALETTE);

export function colorOf(key: string) {
  return PALETTE[key] ?? PALETTE.violet!;
}

export function gradientOf(key: string) {
  const c = colorOf(key);
  return `linear-gradient(135deg, ${c.from}, ${c.to})`;
}

/* ------------------------------------------------------------------ time */
const timeFmt = new Intl.DateTimeFormat("ru-RU", { hour: "2-digit", minute: "2-digit" });
const dayFmt = new Intl.DateTimeFormat("ru-RU", { day: "numeric", month: "long" });
const dateTimeFmt = new Intl.DateTimeFormat("ru-RU", {
  day: "2-digit",
  month: "short",
  hour: "2-digit",
  minute: "2-digit",
});

export const toDate = (iso: string) => {
  const value = new Date(iso);
  return Number.isNaN(value.getTime()) ? new Date() : value;
};

export const hhmm = (iso: string) => timeFmt.format(toDate(iso));
export const dateTime = (iso: string) => dateTimeFmt.format(toDate(iso));

export function dayLabel(iso: string): string {
  const date = toDate(iso);
  const today = new Date();
  const yesterday = new Date(today);
  yesterday.setDate(today.getDate() - 1);
  if (isSameDay(date, today)) return "Сегодня";
  if (isSameDay(date, yesterday)) return "Вчера";
  return dayFmt.format(date);
}

export function isSameDay(a: Date, b: Date) {
  return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
}

export function lastSeen(iso: string | null): string {
  if (!iso) return "был(а) давно";
  const diff = (Date.now() - toDate(iso).getTime()) / 1000;
  if (diff < 60) return "был(а) только что";
  if (diff < 3600) return `был(а) ${Math.floor(diff / 60)} мин назад`;
  if (diff < 86400) return `был(а) ${Math.floor(diff / 3600)} ч назад`;
  return `был(а) ${dayFmt.format(toDate(iso))}`;
}

/* ------------------------------------------------------------- display */
export function initialsOf(name: string): string {
  return name
    .trim()
    .split(/\s+/)
    .slice(0, 2)
    .map((part) => part[0]?.toUpperCase() ?? "")
    .join("");
}

/** Подпись для списка чатов: кто и что написал. */
export function previewOf(chat: Chat, me: User | null): string {
  const message = chat.last_message;
  if (!message) return "Сообщений пока нет";
  if (message.kind === "system") return message.body;
  if (chat.kind === "dm") return message.body;
  const who = message.author?.id === me?.id ? "Вы" : (message.author?.display_name.split(" ")[0] ?? "Кто-то");
  return `${who}: ${message.body}`;
}

export function shortName(displayName: string) {
  return displayName.split(" ")[0] ?? displayName;
}

export function memberLabel(chat: Chat, me: User | null): string {
  if (chat.kind === "dm") {
    const other = chat.members.find((m: UserBrief) => m.id !== me?.id);
    return other?.is_online ? "в сети" : "не в сети";
  }
  return `${chat.member_count} ${plural(chat.member_count, "участник", "участника", "участников")}`;
}

export function plural(n: number, one: string, few: string, many: string) {
  const mod10 = n % 10;
  const mod100 = n % 100;
  if (mod10 === 1 && mod100 !== 11) return one;
  if (mod10 >= 2 && mod10 <= 4 && (mod100 < 10 || mod100 >= 20)) return few;
  return many;
}

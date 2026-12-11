import { gradientOf } from "../lib/format";

interface AvatarProps {
  emoji?: string;
  color?: string;
  size?: number;
  online?: boolean;
  ring?: boolean;
  className?: string;
  title?: string;
}

/** Аватар = эмодзи на градиенте. Онлай-точка опциональна. */
export function Avatar({ emoji = "🙂", color = "violet", size = 40, online, ring, className = "", title }: AvatarProps) {
  return (
    <span className={`relative inline-flex shrink-0 ${className}`} title={title}>
      <span
        className="grid place-items-center rounded-2xl font-semibold text-white shadow-lg"
        style={{
          width: size,
          height: size,
          background: gradientOf(color),
          fontSize: Math.round(size * 0.48),
          boxShadow: ring ? `0 0 0 2px rgba(255,255,255,.14), 0 8px 22px -10px rgba(0,0,0,.9)` : undefined,
        }}
      >
        <span style={{ lineHeight: 1 }}>{emoji}</span>
      </span>
      {online !== undefined && (
        <span
          className={`absolute -right-0.5 -bottom-0.5 rounded-full border-2 border-ink-900 transition-colors ${
            online ? "bg-emerald-400" : "bg-ink-500"
          }`}
          style={{ width: Math.max(9, size * 0.28), height: Math.max(9, size * 0.28) }}
        />
      )}
    </span>
  );
}

export function AvatarStack({
  users,
  max = 4,
  size = 22,
}: {
  users: { id: number; avatar_emoji: string; avatar_color: string; display_name: string }[];
  max?: number;
  size?: number;
}) {
  const shown = users.slice(0, max);
  const rest = users.length - shown.length;
  return (
    <div className="flex items-center">
      {shown.map((user, index) => (
        <span key={user.id} style={{ marginLeft: index === 0 ? 0 : -7, zIndex: max - index }} title={user.display_name}>
          <Avatar emoji={user.avatar_emoji} color={user.avatar_color} size={size} />
        </span>
      ))}
      {rest > 0 && (
        <span
          className="grid place-items-center rounded-2xl bg-white/10 text-[10px] font-bold text-ink-200"
          style={{ width: size, height: size, marginLeft: -7 }}
        >
          +{rest}
        </span>
      )}
    </div>
  );
}

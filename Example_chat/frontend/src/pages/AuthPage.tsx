import { useEffect, useState } from "react";
import { useNavigate } from "react-router-dom";
import { AtSign, Lock, MessageCircle, Sparkles, ShieldCheck, Zap } from "lucide-react";
import { DEMO_ACCOUNTS } from "../lib/api";
import { useAuth } from "../lib/auth";
import { Avatar } from "../components/Avatar";
import { Button, Input } from "../components/ui";

const FEATURES = [
  { icon: Zap, title: "Realtime на Centrifugo", text: "Сообщения, presence и индикатор печати долетают мгновенно." },
  { icon: Sparkles, title: "Эмодзи и ссылки", text: "Пикер, автозамена :smile: → 😄 и разметка ссылок в тексте." },
  { icon: ShieldCheck, title: "Админка", text: "Пользователи, чаты, модерация сообщений и рассылка объявлений." },
];

export function AuthPage() {
  const { login, register, loggingIn, error, clearError, user } = useAuth();
  const navigate = useNavigate();

  const [mode, setMode] = useState<"login" | "register">("login");
  const [username, setUsername] = useState("");
  const [displayName, setDisplayName] = useState("");
  const [password, setPassword] = useState("");
  const [emoji, setEmoji] = useState("🙂");

  useEffect(() => {
    if (user) navigate("/", { replace: true });
  }, [user, navigate]);

  const submit = async (event: React.FormEvent) => {
    event.preventDefault();
    clearError();
    const ok =
      mode === "login"
        ? await login(username, password)
        : await register({
            username,
            display_name: displayName || username,
            password,
            avatar_emoji: emoji,
          });
    if (ok) navigate("/", { replace: true });
  };

  const fillDemo = (account: (typeof DEMO_ACCOUNTS)[number]) => {
    setMode("login");
    setUsername(account.username);
    setPassword(account.password);
    clearError();
  };

  return (
    <div className="relative z-10 flex h-full w-full items-center justify-center overflow-y-auto p-4">
      <div className="grid w-full max-w-5xl overflow-hidden rounded-[28px] shadow-2xl shadow-black/50 lg:grid-cols-[1.05fr_1fr]">
        {/* левая часть — питч */}
        <div className="glass hidden flex-col justify-between gap-10 p-10 lg:flex">
          <div className="flex items-center gap-3">
            <span className="grid size-11 place-items-center rounded-2xl bg-gradient-to-br from-brand-500 to-accent-500 shadow-lg shadow-brand-500/40">
              <MessageCircle className="size-6 text-white" />
            </span>
            <div>
              <p className="text-gradient text-xl font-extrabold">Cefira Chat</p>
              <p className="text-xs text-ink-400">FastAPI · Centrifugo · SQLite · React</p>
            </div>
          </div>

          <div className="space-y-6">
            <h1 className="text-3xl leading-tight font-extrabold text-white">
              Общий чат команды
              <br />
              <span className="text-gradient">и личные диалоги</span>
            </h1>
            <ul className="space-y-4">
              {FEATURES.map((feature) => (
                <li key={feature.title} className="flex gap-3">
                  <span className="grid size-9 shrink-0 place-items-center rounded-xl bg-white/8 text-brand-300">
                    <feature.icon className="size-4" />
                  </span>
                  <span>
                    <span className="block text-sm font-bold text-white">{feature.title}</span>
                    <span className="block text-[13px] text-ink-200/70">{feature.text}</span>
                  </span>
                </li>
              ))}
            </ul>
          </div>

          <p className="text-xs text-ink-500">
            Демонстрационные данные засеиваются при первом запуске. Всё работает локально.
          </p>
        </div>

        {/* правая часть — форма */}
        <div className="glass flex flex-col gap-6 bg-ink-900/70 p-7 sm:p-10">
          <div className="lg:hidden">
            <p className="text-gradient text-2xl font-extrabold">Cefira Chat</p>
            <p className="text-xs text-ink-400">FastAPI · Centrifugo · SQLite · React</p>
          </div>

          <div className="flex gap-1 rounded-2xl bg-white/5 p-1">
            {(
              [
                { id: "login", label: "Вход" },
                { id: "register", label: "Регистрация" },
              ] as const
            ).map((item) => (
              <button
                key={item.id}
                onClick={() => {
                  setMode(item.id);
                  clearError();
                }}
                className={`flex-1 rounded-xl py-2 text-sm font-bold transition ${
                  mode === item.id ? "bg-white/12 text-white shadow" : "text-ink-400 hover:text-ink-100"
                }`}
              >
                {item.label}
              </button>
            ))}
          </div>

          <form onSubmit={submit} className="space-y-3.5">
            <div className="relative">
              <AtSign className="pointer-events-none absolute top-1/2 left-3.5 size-4 -translate-y-1/2 text-ink-500" />
              <Input
                value={username}
                onChange={(event) => setUsername(event.target.value)}
                placeholder="Логин"
                autoComplete="username"
                required
                minLength={3}
                className="pl-10"
              />
            </div>

            {mode === "register" && (
              <>
                <Input
                  value={displayName}
                  onChange={(event) => setDisplayName(event.target.value)}
                  placeholder="Отображаемое имя"
                  autoComplete="name"
                />
                <div className="flex items-center gap-3">
                  <Avatar emoji={emoji} color="violet" size={44} ring />
                  <div className="flex flex-wrap gap-1.5">
                    {["🙂", "🚀", "🎨", "🎧", "🌸", "🦊", "🐼", "👑", "🧑‍💻", "⚡"].map((candidate) => (
                      <button
                        key={candidate}
                        type="button"
                        onClick={() => setEmoji(candidate)}
                        className={`grid size-9 place-items-center rounded-xl text-lg transition ${
                          emoji === candidate ? "bg-brand-500/30 ring-1 ring-brand-400" : "bg-white/5 hover:bg-white/12"
                        }`}
                      >
                        {candidate}
                      </button>
                    ))}
                  </div>
                </div>
              </>
            )}

            <div className="relative">
              <Lock className="pointer-events-none absolute top-1/2 left-3.5 size-4 -translate-y-1/2 text-ink-500" />
              <Input
                type="password"
                value={password}
                onChange={(event) => setPassword(event.target.value)}
                placeholder={mode === "register" ? "Пароль (минимум 6 символов)" : "Пароль"}
                autoComplete={mode === "register" ? "new-password" : "current-password"}
                required
                minLength={6}
                className="pl-10"
              />
            </div>

            {error && (
              <p className="animate-slide-up rounded-xl border border-rose-400/25 bg-rose-500/12 px-3 py-2 text-sm text-rose-200">
                {error}
              </p>
            )}

            <Button type="submit" size="lg" loading={loggingIn} className="w-full">
              {mode === "login" ? "Войти в чат" : "Создать аккаунт"}
            </Button>
          </form>

          <div>
            <p className="mb-2 text-xs font-semibold tracking-wide text-ink-400 uppercase">Демо-входы — нажмите, чтобы подставить</p>
            <div className="grid gap-1.5 sm:grid-cols-2">
              {DEMO_ACCOUNTS.map((account) => (
                <button
                  key={account.username}
                  type="button"
                  onClick={() => fillDemo(account)}
                  className="glass-soft flex items-center gap-2.5 rounded-xl px-2.5 py-2 text-left transition hover:bg-white/10"
                >
                  <span className="grid size-8 place-items-center rounded-lg bg-white/8 text-sm">{account.role === "админ" ? "👑" : "•"}</span>
                  <span className="min-w-0">
                    <span className="block truncate text-[13px] font-semibold text-white">
                      {account.username} / {account.password}
                    </span>
                    <span className="block truncate text-[11px] text-ink-400">{account.name}</span>
                  </span>
                </button>
              ))}
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}

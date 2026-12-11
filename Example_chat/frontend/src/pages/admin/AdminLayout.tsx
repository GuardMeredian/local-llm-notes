import { NavLink, Outlet, useNavigate } from "react-router-dom";
import { ArrowLeft, MessagesSquare, ShieldCheck, Users, Hash, LayoutDashboard } from "lucide-react";
import type { User } from "../../lib/api";
import { IconButton } from "../../components/ui";

const TABS = [
  { to: "/admin", label: "Обзор", icon: LayoutDashboard, end: true },
  { to: "/admin/users", label: "Пользователи", icon: Users, end: false },
  { to: "/admin/chats", label: "Чаты", icon: Hash, end: false },
  { to: "/admin/messages", label: "Сообщения", icon: MessagesSquare, end: false },
];

export function AdminLayout({ me }: { me: User }) {
  const navigate = useNavigate();
  return (
    <div className="relative z-10 flex h-full w-full flex-col gap-3 p-3">
      <header className="glass flex flex-wrap items-center gap-3 rounded-3xl px-4 py-3">
        <IconButton label="Вернуться в чат" onClick={() => navigate("/")}>
          <ArrowLeft className="size-4" />
        </IconButton>
        <span className="grid size-9 place-items-center rounded-xl bg-gradient-to-br from-amber-400 to-rose-500 shadow-lg shadow-amber-500/25">
          <ShieldCheck className="size-5 text-white" />
        </span>
        <div className="min-w-0">
          <p className="text-[15px] leading-tight font-extrabold text-white">Администрирование</p>
          <p className="truncate text-[11px] text-ink-400">Cefira Chat · панель управления</p>
        </div>

        <nav className="ml-auto flex flex-wrap gap-1 rounded-2xl bg-white/5 p-1">
          {TABS.map((tab) => (
            <NavLink
              key={tab.to}
              to={tab.to}
              end={tab.end}
              className={({ isActive }) =>
                `flex items-center gap-1.5 rounded-xl px-3 py-1.5 text-[13px] font-semibold transition ${
                  isActive ? "bg-white/14 text-white shadow" : "text-ink-400 hover:text-ink-100"
                }`
              }
            >
              <tab.icon className="size-3.5" />
              <span className="hidden sm:inline">{tab.label}</span>
            </NavLink>
          ))}
        </nav>
      </header>

      <main className="glass scroll-thin min-h-0 flex-1 overflow-y-auto rounded-3xl p-4 sm:p-6">
        <Outlet />
      </main>

      <p className="px-2 text-center text-[11px] text-ink-500">
        Вошли как {me.display_name} · права администратора
      </p>
    </div>
  );
}

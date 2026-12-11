import { Navigate, Route, Routes } from "react-router-dom";
import { MessageCircle } from "lucide-react";
import { useAuth } from "./lib/auth";
import { RealtimeProvider } from "./lib/realtime";
import { AuthPage } from "./pages/AuthPage";
import { ChatLayout } from "./pages/ChatLayout";
import { AdminLayout } from "./pages/admin/AdminLayout";
import { DashboardPage } from "./pages/admin/DashboardPage";
import { UsersPage } from "./pages/admin/UsersPage";
import { ChatsPage } from "./pages/admin/ChatsPage";
import { MessagesPage } from "./pages/admin/MessagesPage";

function Splash() {
  return (
    <div className="relative z-10 grid h-full w-full place-items-center">
      <div className="flex flex-col items-center gap-4 animate-fade-in">
        <span className="grid size-14 animate-pulse place-items-center rounded-2xl bg-gradient-to-br from-brand-500 to-accent-500 shadow-2xl shadow-brand-500/40">
          <MessageCircle className="size-7 text-white" />
        </span>
        <p className="text-gradient text-sm font-bold">Проверяем сессию…</p>
      </div>
    </div>
  );
}

export function App() {
  const { user, ready } = useAuth();

  if (!ready) return <Splash />;

  if (!user) {
    return (
      <Routes>
        <Route path="*" element={<AuthPage />} />
      </Routes>
    );
  }

  return (
    <RealtimeProvider user={user}>
      <Routes>
        <Route path="/login" element={<Navigate to="/" replace />} />
        <Route path="/" element={<ChatLayout me={user} />} />
        <Route path="/c/:chatId" element={<ChatLayout me={user} />} />

        {user.role === "admin" && (
          <Route path="/admin" element={<AdminLayout me={user} />}>
            <Route index element={<DashboardPage />} />
            <Route path="users" element={<UsersPage me={user} />} />
            <Route path="chats" element={<ChatsPage />} />
            <Route path="messages" element={<MessagesPage />} />
          </Route>
        )}

        <Route path="*" element={<Navigate to="/" replace />} />
      </Routes>
    </RealtimeProvider>
  );
}

import { useEffect, useState } from "react";
import { useNavigate, useParams } from "react-router-dom";
import { Menu, MessageSquarePlus, Plus, MessagesSquare } from "lucide-react";
import type { User } from "../lib/api";
import { useChats } from "../lib/queries";
import { ChatView } from "../components/ChatView";
import { Sidebar } from "../components/Sidebar";
import { ProfileModal } from "../components/ProfileModal";
import { NewGroupModal } from "../components/NewGroupModal";
import { Button, EmptyState, IconButton } from "../components/ui";

export function ChatLayout({ me }: { me: User }) {
  const navigate = useNavigate();
  const params = useParams();
  const chatId = Number(params.chatId ?? NaN);
  const chatsQuery = useChats();

  const [drawer, setDrawer] = useState(false);
  const [profile, setProfile] = useState(false);
  const [group, setGroup] = useState(false);

  // на мобильных закрытие шторки при смене адреса
  useEffect(() => setDrawer(false), [params.chatId]);

  // корень → первый чат
  useEffect(() => {
    if (!Number.isNaN(chatId)) return;
    const first = chatsQuery.data?.[0];
    if (first) navigate(`/c/${first.id}`, { replace: true });
  }, [chatId, chatsQuery.data, navigate]);

  const sidebar = (
    <Sidebar
      me={me}
      activeChatId={Number.isNaN(chatId) ? null : chatId}
      onOpenProfile={() => setProfile(true)}
      onNewGroup={() => setGroup(true)}
      onClosed={() => setDrawer(false)}
    />
  );

  return (
    <div className="relative z-10 flex h-full w-full gap-3 p-3">
      {/* десктоп */}
      <div className="glass hidden w-[21rem] shrink-0 rounded-3xl md:block xl:w-[23rem]">{sidebar}</div>

      {/* мобильная шторка */}
      {drawer && (
        <div className="fixed inset-0 z-50 md:hidden">
          <div className="absolute inset-0 animate-fade-in bg-black/60 backdrop-blur-sm" onClick={() => setDrawer(false)} />
          <div className="glass absolute inset-y-2 left-2 w-[min(20rem,88vw)] animate-slide-right rounded-3xl">{sidebar}</div>
        </div>
      )}

      <main className="glass flex min-w-0 flex-1 flex-col overflow-hidden rounded-3xl">
        <div className="flex items-center gap-2 border-b border-white/8 p-2 md:hidden">
          <IconButton label="Меню" onClick={() => setDrawer(true)}>
            <Menu className="size-5" />
          </IconButton>
          <span className="text-gradient text-sm font-extrabold">Cefira Chat</span>
          <IconButton label="Новая группа" onClick={() => setGroup(true)} className="ml-auto">
            <Plus className="size-5" />
          </IconButton>
        </div>

        {Number.isNaN(chatId) ? (
          chatsQuery.isLoading ? null : chatsQuery.data && chatsQuery.data.length > 0 ? null : (
            <EmptyState
              icon={<MessagesSquare className="size-6" />}
              title="Выберите чат"
              hint="Слева — ваши чаты и люди. Начните личный диалог или создайте группу."
              action={
                <Button size="sm" onClick={() => setGroup(true)}>
                  <MessageSquarePlus className="size-4" /> Создать группу
                </Button>
              }
            />
          )
        ) : (
          <ChatView key={chatId} chatId={chatId} me={me} />
        )}
      </main>

      <ProfileModal open={profile} onClose={() => setProfile(false)} me={me} />
      <NewGroupModal open={group} onClose={() => setGroup(false)} me={me} />
    </div>
  );
}

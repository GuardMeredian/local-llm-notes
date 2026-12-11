import { memo, useEffect, useRef } from "react";
import { Check, CheckCheck, CornerDownLeft, Pencil, Trash2 } from "lucide-react";
import type { Message, User } from "../lib/api";
import { tokenize } from "../lib/emoji";
import { dayLabel, hhmm, isSameDay, shortName } from "../lib/format";
import { Avatar } from "./Avatar";

/* --------------------------------------------------------- text render */
function RichText({ text }: { text: string }) {
  return (
    <>
      {tokenize(text).map((token, index) => {
        if (token.type === "link") {
          const href = token.value.startsWith("http") ? token.value : `https://${token.value}`;
          return (
            <a
              key={index}
              href={href}
              target="_blank"
              rel="noreferrer noopener"
              className="underline decoration-white/40 underline-offset-2 transition hover:decoration-white"
            >
              {token.value}
            </a>
          );
        }
        if (token.type === "mention") {
          return (
            <span key={index} className="rounded-md bg-white/15 px-1 font-semibold text-brand-300">
              {token.value}
            </span>
          );
        }
        return <span key={index}>{token.value}</span>;
      })}
    </>
  );
}

/* ----------------------------------------------------------- one item */
interface ItemProps {
  message: Message;
  me: User;
  grouped: boolean;
  replyTo?: Message;
  readByPeer: boolean;
  onReply: (message: Message) => void;
  onEdit: (message: Message) => void;
  onDelete: (message: Message) => void;
}

const MessageItem = memo(function MessageItem({
  message,
  me,
  grouped,
  replyTo,
  readByPeer,
  onReply,
  onEdit,
  onDelete,
}: ItemProps) {
  const own = message.author?.id === me.id;
  const canModerate = own || me.role === "admin";

  if (message.kind === "system") {
    return (
      <div className="my-3 flex justify-center">
        <span className="glass-soft animate-fade-in rounded-full px-3 py-1 text-xs text-ink-200/80">{message.body}</span>
      </div>
    );
  }

  return (
    <div
      className={`group flex w-full gap-2.5 ${grouped ? "mt-0.5" : "mt-3"} ${own ? "flex-row-reverse" : "flex-row"}`}
    >
      {!own ? (
        grouped ? (
          <span className="w-9 shrink-0" />
        ) : (
          <Avatar emoji={message.author?.avatar_emoji} color={message.author?.avatar_color} size={36} />
        )
      ) : null}

      <div className={`flex min-w-0 max-w-[min(78%,42rem)] flex-col ${own ? "items-end" : "items-start"}`}>
        {!own && !grouped && (
          <span className="mb-1 px-1 text-xs font-semibold text-ink-200/80">
            {shortName(message.author?.display_name ?? "Гость")}
          </span>
        )}

        <div className="relative flex items-end gap-1.5">
          {/* hover actions */}
          <div
            className={`mb-1 flex gap-0.5 opacity-0 transition group-hover:opacity-100 ${own ? "flex-row" : "flex-row-reverse"}`}
          >
            <button
              onClick={() => onReply(message)}
              className="grid size-7 place-items-center rounded-lg bg-white/8 text-ink-200 transition hover:bg-white/16 hover:text-white"
              title="Ответить"
            >
              <CornerDownLeft className="size-3.5" />
            </button>
            {own && (
              <button
                onClick={() => onEdit(message)}
                className="grid size-7 place-items-center rounded-lg bg-white/8 text-ink-200 transition hover:bg-white/16 hover:text-white"
                title="Редактировать"
              >
                <Pencil className="size-3.5" />
              </button>
            )}
            {canModerate && (
              <button
                onClick={() => onDelete(message)}
                className="grid size-7 place-items-center rounded-lg bg-white/8 text-ink-200 transition hover:bg-rose-500/25 hover:text-rose-200"
                title="Удалить"
              >
                <Trash2 className="size-3.5" />
              </button>
            )}
          </div>

          <div
            className={`animate-slide-up rounded-2xl px-3.5 py-2 text-[15px] leading-relaxed break-words whitespace-pre-wrap shadow-lg shadow-black/20 ${
              own
                ? "rounded-br-md bg-gradient-to-br from-brand-500 to-accent-500 text-white"
                : "glass-soft rounded-bl-md text-ink-50"
            }`}
          >
            {replyTo && (
              <div className="mb-1.5 border-l-2 border-white/45 pl-2 text-[13px] opacity-80">
                <span className="block text-[11px] font-bold">{shortName(replyTo.author?.display_name ?? "")}</span>
                <span className="line-clamp-2">{replyTo.body}</span>
              </div>
            )}
            {message.is_deleted ? (
              <span className="italic opacity-70">сообщение удалено</span>
            ) : (
              <RichText text={message.body} />
            )}
            <span className={`ml-2 inline-flex translate-y-0.5 items-center gap-1 text-[11px] ${own ? "text-white/75" : "text-ink-400"}`}>
              {message.edited_at && !message.is_deleted && <em>изменено</em>}
              {hhmm(message.created_at)}
              {own &&
                (readByPeer ? <CheckCheck className="size-3.5 text-emerald-200" /> : <Check className="size-3.5 opacity-70" />)}
            </span>
          </div>
        </div>
      </div>
    </div>
  );
});

/* ------------------------------------------------------------- list */
interface ListProps {
  messages: Message[];
  me: User;
  replyTo: Message | null;
  readAt: number;              // метка прочтения собеседника (мс), 0 — неизвестно
  onReply: (message: Message) => void;
  onEdit: (message: Message) => void;
  onDelete: (message: Message) => void;
}

export function MessageList({ messages, me, replyTo, readAt, onReply, onEdit, onDelete }: ListProps) {
  const byId = new Map(messages.map((message) => [message.id, message]));
  const containerRef = useRef<HTMLDivElement>(null);
  const firstRender = useRef(true);

  // прокручиваем к ответу, когда его выбирают
  useEffect(() => {
    if (!replyTo || firstRender.current) return;
    const node = containerRef.current?.querySelector<HTMLElement>(`[data-message="${replyTo.id}"]`);
    node?.scrollIntoView({ behavior: "smooth", block: "center" });
  }, [replyTo]);

  useEffect(() => {
    firstRender.current = false;
  }, []);

  let previous: Message | null = null;
  let previousDate: Date | null = null;

  return (
    <div ref={containerRef} className="flex flex-col px-3 py-4 sm:px-6">
      {messages.map((message) => {
        const date = new Date(message.created_at);
        const showDay = !previousDate || !isSameDay(date, previousDate);
        previousDate = date;

        const grouped =
          !!previous &&
          !showDay &&
          previous.author?.id === message.author?.id &&
          previous.kind === "text" &&
          message.kind === "text" &&
          date.getTime() - new Date(previous.created_at).getTime() < 5 * 60 * 1000;

        const node = (
          <div key={message.id} data-message={message.id}>
            {showDay && (
              <div className="my-4 flex items-center gap-3">
                <span className="h-px flex-1 bg-white/8" />
                <span className="rounded-full bg-white/6 px-3 py-1 text-[11px] font-semibold tracking-wide text-ink-200/80">
                  {dayLabel(message.created_at)}
                </span>
                <span className="h-px flex-1 bg-white/8" />
              </div>
            )}
            <MessageItem
              message={message}
              me={me}
              grouped={grouped}
              replyTo={message.reply_to_id ? byId.get(message.reply_to_id) : undefined}
              readByPeer={readAt > 0 && new Date(message.created_at).getTime() <= readAt}
              onReply={onReply}
              onEdit={onEdit}
              onDelete={onDelete}
            />
          </div>
        );
        previous = message;
        return node;
      })}
    </div>
  );
}

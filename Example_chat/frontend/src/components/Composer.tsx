import { useEffect, useRef, useState } from "react";
import { ArrowUp, Pencil, Smile, X } from "lucide-react";
import type { Message } from "../lib/api";
import { api } from "../lib/api";
import { EmojiPickerPane } from "./EmojiPicker";
import { shortName } from "../lib/format";

interface ComposerProps {
  chatId: number;
  replyTo: Message | null;
  editing: Message | null;
  onCancelReply: () => void;
  onCancelEdit: () => void;
  onSubmit: (text: string) => Promise<void>;
}

const TYPING_THROTTLE = 1800;

export function Composer({
  chatId,
  replyTo,
  editing,
  onCancelReply,
  onCancelEdit,
  onSubmit,
}: ComposerProps) {
  const [value, setValue] = useState("");
  const [pickerOpen, setPickerOpen] = useState(false);
  const [sending, setSending] = useState(false);
  const textareaRef = useRef<HTMLTextAreaElement>(null);
  const pickerAnchor = useRef<HTMLDivElement>(null);
  const lastTypingPing = useRef(0);
  const typingStopTimer = useRef<number | null>(null);

  // режим редактирования — переносим текст в поле
  useEffect(() => {
    if (editing) {
      setValue(editing.body);
      textareaRef.current?.focus();
    }
  }, [editing]);

  useEffect(() => {
    setValue("");
    setPickerOpen(false);
  }, [chatId]);

  // авто-высота
  useEffect(() => {
    const node = textareaRef.current;
    if (!node) return;
    node.style.height = "0px";
    node.style.height = `${Math.min(node.scrollHeight, 180)}px`;
  }, [value]);

  // закрытие пикера по клику снаружи
  useEffect(() => {
    if (!pickerOpen) return;
    const onDown = (event: MouseEvent) => {
      if (!pickerAnchor.current?.contains(event.target as Node)) setPickerOpen(false);
    };
    window.addEventListener("mousedown", onDown);
    return () => window.removeEventListener("mousedown", onDown);
  }, [pickerOpen]);

  const pingTyping = (typing: boolean) => {
    const now = Date.now();
    if (typing) {
      if (now - lastTypingPing.current > TYPING_THROTTLE) {
        lastTypingPing.current = now;
        void api.typing(chatId, true).catch(() => undefined);
      }
      if (typingStopTimer.current) window.clearTimeout(typingStopTimer.current);
      typingStopTimer.current = window.setTimeout(() => {
        void api.typing(chatId, false).catch(() => undefined);
        lastTypingPing.current = 0;
      }, 2600);
    } else {
      if (typingStopTimer.current) window.clearTimeout(typingStopTimer.current);
      lastTypingPing.current = 0;
      void api.typing(chatId, false).catch(() => undefined);
    }
  };

  useEffect(() => () => void api.typing(chatId, false).catch(() => undefined), [chatId]);

  const insertEmoji = (emoji: string) => {
    const node = textareaRef.current;
    const start = node?.selectionStart ?? value.length;
    const end = node?.selectionEnd ?? value.length;
    const next = value.slice(0, start) + emoji + value.slice(end);
    setValue(next);
    requestAnimationFrame(() => {
      node?.focus();
      const caret = start + emoji.length;
      node?.setSelectionRange(caret, caret);
    });
  };

  const submit = async () => {
    const text = value.trim();
    if (!text || sending) return;
    setSending(true);
    pingTyping(false);
    try {
      await onSubmit(text);
      setValue("");
    } finally {
      setSending(false);
    }
  };

  const banner = editing ? (
    <div className="flex items-center gap-2 border-b border-white/8 bg-brand-500/10 px-4 py-2 text-sm">
      <Pencil className="size-3.5 text-brand-300" />
      <span className="text-ink-200">
        Редактирование сообщения от{" "}
        <b className="text-white">{shortName(editing.author?.display_name ?? "")}</b>
      </span>
      <button onClick={onCancelEdit} className="ml-auto text-ink-400 transition hover:text-white">
        <X className="size-4" />
      </button>
    </div>
  ) : replyTo ? (
    <div className="flex items-center gap-2 border-b border-white/8 bg-white/5 px-4 py-2 text-sm">
      <span className="h-8 w-0.5 rounded bg-brand-400" />
      <span className="min-w-0 truncate text-ink-200">
        <b className="text-white">{shortName(replyTo.author?.display_name ?? "")}</b> {replyTo.body}
      </span>
      <button onClick={onCancelReply} className="ml-auto text-ink-400 transition hover:text-white">
        <X className="size-4" />
      </button>
    </div>
  ) : null;

  return (
    <div className="relative border-t border-white/8 bg-ink-900/60 backdrop-blur-xl">
      {banner}
      <div className="flex items-end gap-2 px-3 py-3 sm:px-4">
        <div ref={pickerAnchor} className="relative">
          <button
            onClick={() => setPickerOpen((open) => !open)}
            className={`grid size-10 place-items-center rounded-xl transition ${
              pickerOpen ? "bg-brand-500/25 text-brand-200" : "text-ink-200 hover:bg-white/10 hover:text-white"
            }`}
            title="Эмодзи"
          >
            <Smile className="size-5" />
          </button>
          {pickerOpen && (
            <div className="absolute bottom-12 left-0 z-50">
              <EmojiPickerPane
                onPick={(emoji) => {
                  insertEmoji(emoji);
                  setPickerOpen(false);
                }}
                onClose={() => setPickerOpen(false)}
              />
            </div>
          )}
        </div>

        <textarea
          ref={textareaRef}
          rows={1}
          value={value}
          placeholder={editing ? "Новый текст сообщения…" : "Напишите сообщение…  :smile: → 😄"}
          onChange={(event) => {
            setValue(event.target.value);
            if (event.target.value.trim()) pingTyping(true);
            else pingTyping(false);
          }}
          onKeyDown={(event) => {
            if (event.key === "Enter" && !event.shiftKey) {
              event.preventDefault();
              void submit();
            }
            if (event.key === "Escape") {
              if (editing) onCancelEdit();
              else if (replyTo) onCancelReply();
            }
          }}
          className="max-h-45 min-h-11 flex-1 resize-none rounded-2xl border border-white/10 bg-white/5 px-4 py-2.5 text-[15px] leading-6 text-white transition placeholder:text-ink-500 focus:border-brand-400/60 focus:bg-white/8 focus:outline-none"
        />

        <button
          onClick={() => void submit()}
          disabled={!value.trim() || sending}
          className="grid size-10 shrink-0 place-items-center rounded-xl bg-gradient-to-br from-brand-500 to-accent-500 text-white shadow-lg shadow-brand-500/30 transition hover:brightness-110 disabled:opacity-40 disabled:shadow-none"
          title="Отправить (Enter)"
        >
          <ArrowUp className="size-5" />
        </button>
      </div>
    </div>
  );
}

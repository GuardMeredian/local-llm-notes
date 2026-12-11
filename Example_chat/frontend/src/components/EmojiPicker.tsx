import { createElement, useEffect, useRef } from "react";
import "emoji-picker-element";
import ruI18n from "emoji-picker-element/i18n/ru_RU";
// Локальный файл эмодзи-данных (RU) — пикер работает и без интернета.
import emojiDataUrl from "emoji-picker-element-data/ru/emojibase/data.json?url";

/**
 * Обёртка над веб-компонентом <emoji-picker>.
 * Рендерим через createElement: у React 19 нет типа для стороннего custom element,
 * а объектными свойствами (dataSource/i18n) делиться через атрибуты нельзя.
 */
export function EmojiPickerPane({
  onPick,
  onClose,
}: {
  onPick: (emoji: string) => void;
  onClose: () => void;
}) {
  const ref = useRef<HTMLElement | null>(null);

  useEffect(() => {
    const element = ref.current;
    if (!element) return;

    const picker = element as unknown as {
      dataSource: string;
      i18n: unknown;
      skinTone: string;
    };
    picker.dataSource = emojiDataUrl;
    picker.i18n = ruI18n;
    picker.skinTone = "1";

    const handler = (event: Event) => {
      const detail = (event as CustomEvent<Record<string, unknown>>).detail as
        | { emoji?: { unicode?: string; url?: string } }
        | undefined;
      // у нативного эмодзи есть unicode, у кастомного — url
      const picked = detail?.emoji?.unicode ?? detail?.emoji?.url;
      if (picked) onPick(picked);
    };
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "Escape") onClose();
    };

    element.addEventListener("emoji-click", handler);
    window.addEventListener("keydown", onKey);
    return () => {
      element.removeEventListener("emoji-click", handler);
      window.removeEventListener("keydown", onKey);
    };
  }, [onPick, onClose]);

  return createElement("emoji-picker", {
    ref,
    class: "animate-pop shadow-2xl shadow-black/50",
  });
}

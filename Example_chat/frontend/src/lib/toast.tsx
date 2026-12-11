import { createContext, useCallback, useContext, useMemo, useRef, useState, type ReactNode } from "react";
import { AlertTriangle, Check, Info, X } from "lucide-react";

export type ToastKind = "success" | "error" | "info";

interface Toast {
  id: number;
  kind: ToastKind;
  title: string;
  body?: string;
}

interface ToastValue {
  push: (toast: Omit<Toast, "id">) => void;
}

const ToastContext = createContext<ToastValue | null>(null);

const ICONS = { success: Check, error: AlertTriangle, info: Info };
const TONES = {
  success: "border-emerald-400/30 bg-emerald-500/12 text-emerald-100",
  error: "border-rose-400/30 bg-rose-500/12 text-rose-100",
  info: "border-brand-400/30 bg-brand-500/12 text-brand-300",
};

export function ToastProvider({ children }: { children: ReactNode }) {
  const [toasts, setToasts] = useState<Toast[]>([]);
  const nextId = useRef(1);

  const remove = useCallback((id: number) => setToasts((list) => list.filter((t) => t.id !== id)), []);

  const push = useCallback(
    (toast: Omit<Toast, "id">) => {
      const id = nextId.current++;
      setToasts((list) => [...list.slice(-3), { ...toast, id }]);
      window.setTimeout(() => remove(id), 4200);
    },
    [remove],
  );

  const value = useMemo(() => ({ push }), [push]);

  return (
    <ToastContext.Provider value={value}>
      {children}
      <div className="pointer-events-none fixed bottom-5 right-5 z-[70] flex w-[min(22rem,calc(100vw-2.5rem))] flex-col gap-2">
        {toasts.map((toast) => {
          const Icon = ICONS[toast.kind];
          return (
            <div
              key={toast.id}
              className={`glass pointer-events-auto flex animate-slide-up items-start gap-3 rounded-2xl px-4 py-3 shadow-2xl shadow-black/40 ${TONES[toast.kind]}`}
            >
              <Icon className="mt-0.5 size-4 shrink-0" />
              <div className="min-w-0 flex-1">
                <p className="text-sm font-semibold leading-snug">{toast.title}</p>
                {toast.body && <p className="mt-0.5 truncate text-xs text-ink-200/80">{toast.body}</p>}
              </div>
              <button onClick={() => remove(toast.id)} className="text-ink-200/60 transition hover:text-white">
                <X className="size-4" />
              </button>
            </div>
          );
        })}
      </div>
    </ToastContext.Provider>
  );
}

export function useToast() {
  const context = useContext(ToastContext);
  if (!context) throw new Error("useToast вне ToastProvider");
  return context;
}

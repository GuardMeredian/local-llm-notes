import { forwardRef, useEffect, type ButtonHTMLAttributes, type InputHTMLAttributes, type ReactNode } from "react";
import { Loader2, X } from "lucide-react";

/* ---------------------------------------------------------------- Button */
type Variant = "primary" | "ghost" | "soft" | "danger" | "outline";
type Size = "sm" | "md" | "lg";

const VARIANTS: Record<Variant, string> = {
  primary:
    "bg-gradient-to-r from-brand-500 to-accent-500 text-white shadow-lg shadow-brand-500/25 hover:brightness-110 active:brightness-95",
  soft: "glass text-ink-50 hover:bg-white/10",
  ghost: "text-ink-200 hover:bg-white/8 hover:text-white",
  outline: "border border-white/12 text-ink-50 hover:border-brand-400/60 hover:bg-white/5",
  danger: "bg-rose-500/15 text-rose-200 border border-rose-400/25 hover:bg-rose-500/25",
};

const SIZES: Record<Size, string> = {
  sm: "h-8 px-3 text-[13px] gap-1.5 rounded-xl",
  md: "h-10 px-4 text-sm gap-2 rounded-xl",
  lg: "h-12 px-5 text-[15px] gap-2 rounded-2xl",
};

interface ButtonProps extends ButtonHTMLAttributes<HTMLButtonElement> {
  variant?: Variant;
  size?: Size;
  loading?: boolean;
}

export const Button = forwardRef<HTMLButtonElement, ButtonProps>(function Button(
  { variant = "primary", size = "md", loading, className = "", children, disabled, ...rest },
  ref,
) {
  return (
    <button
      ref={ref}
      disabled={disabled || loading}
      className={`inline-flex select-none items-center justify-center font-semibold transition-all duration-150 focus-visible:ring-2 focus-visible:ring-brand-400/70 focus-visible:outline-none disabled:cursor-not-allowed disabled:opacity-55 ${VARIANTS[variant]} ${SIZES[size]} ${className}`}
      {...rest}
    >
      {loading && <Loader2 className="size-4 animate-spin" />}
      {children}
    </button>
  );
});

/* ------------------------------------------------------------ IconButton */
export const IconButton = forwardRef<HTMLButtonElement, ButtonHTMLAttributes<HTMLButtonElement> & { label: string }>(
  function IconButton({ label, className = "", ...rest }, ref) {
    return (
      <button
        ref={ref}
        aria-label={label}
        title={label}
        className="grid size-9 shrink-0 place-items-center rounded-xl text-ink-200 transition hover:bg-white/10 hover:text-white focus-visible:ring-2 focus-visible:ring-brand-400/70 focus-visible:outline-none disabled:opacity-40"
        {...rest}
      />
    );
  },
);

/* ----------------------------------------------------------------- Input */
interface InputProps extends InputHTMLAttributes<HTMLInputElement> {
  hint?: string;
  invalid?: boolean;
}

export const Input = forwardRef<HTMLInputElement, InputProps>(function Input(
  { hint, invalid, className = "", ...rest },
  ref,
) {
  return (
    <label className="block">
      <input
        ref={ref}
        className={`h-11 w-full rounded-xl border bg-white/5 px-3.5 text-[15px] text-white transition placeholder:text-ink-500 focus:border-brand-400/70 focus:bg-white/8 focus:outline-none ${
          invalid ? "border-rose-400/60" : "border-white/10"
        } ${className}`}
        {...rest}
      />
      {hint && <span className="mt-1 block text-xs text-ink-400">{hint}</span>}
    </label>
  );
});

/* ----------------------------------------------------------------- Field */
export function Field({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div className="space-y-1.5">
      <span className="text-xs font-semibold tracking-wide text-ink-400 uppercase">{label}</span>
      {children}
    </div>
  );
}

/* ----------------------------------------------------------------- Badge */
export function Badge({
  children,
  tone = "neutral",
  className = "",
}: {
  children: ReactNode;
  tone?: "neutral" | "brand" | "success" | "danger" | "warn";
  className?: string;
}) {
  const tones = {
    neutral: "bg-white/8 text-ink-200 border-white/10",
    brand: "bg-brand-500/15 text-brand-300 border-brand-400/25",
    success: "bg-emerald-500/15 text-emerald-300 border-emerald-400/25",
    danger: "bg-rose-500/15 text-rose-300 border-rose-400/25",
    warn: "bg-amber-500/15 text-amber-300 border-amber-400/25",
  };
  return (
    <span
      className={`inline-flex items-center gap-1 rounded-lg border px-2 py-0.5 text-[11px] font-semibold whitespace-nowrap ${tones[tone]} ${className}`}
    >
      {children}
    </span>
  );
}

/* ----------------------------------------------------------------- Modal */
export function Modal({
  open,
  onClose,
  title,
  description,
  children,
  footer,
  width = "max-w-md",
}: {
  open: boolean;
  onClose: () => void;
  title: string;
  description?: string;
  children?: ReactNode;
  footer?: ReactNode;
  width?: string;
}) {
  useEffect(() => {
    if (!open) return;
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "Escape") onClose();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [open, onClose]);

  if (!open) return null;
  return (
    <div className="fixed inset-0 z-60 grid place-items-center p-4">
      <div className="absolute inset-0 animate-fade-in bg-black/65 backdrop-blur-sm" onClick={onClose} />
      <div className={`glass relative w-full ${width} animate-pop rounded-3xl p-6 shadow-2xl shadow-black/50`}>
        <div className="mb-4 flex items-start justify-between gap-4">
          <div>
            <h2 className="text-lg font-bold text-white">{title}</h2>
            {description && <p className="mt-1 text-sm text-ink-200/75">{description}</p>}
          </div>
          <IconButton label="Закрыть" onClick={onClose}>
            <X className="size-4" />
          </IconButton>
        </div>
        {children}
        {footer && <div className="mt-6 flex justify-end gap-2">{footer}</div>}
      </div>
    </div>
  );
}

/* -------------------------------------------------------------- Spinner */
export function Spinner({ className = "size-5" }: { className?: string }) {
  return <Loader2 className={`${className} animate-spin text-brand-300`} />;
}

export function LoadingBlock({ label = "Загружаем…" }: { label?: string }) {
  return (
    <div className="flex h-full min-h-40 flex-col items-center justify-center gap-3 text-ink-400">
      <Spinner className="size-6" />
      <span className="text-sm">{label}</span>
    </div>
  );
}

/* ------------------------------------------------------------ EmptyState */
export function EmptyState({
  icon,
  title,
  hint,
  action,
}: {
  icon: ReactNode;
  title: string;
  hint?: string;
  action?: ReactNode;
}) {
  return (
    <div className="flex h-full flex-col items-center justify-center gap-3 px-6 text-center">
      <div className="grid size-14 place-items-center rounded-2xl bg-white/6 text-brand-300">{icon}</div>
      <p className="text-[15px] font-semibold text-white">{title}</p>
      {hint && <p className="max-w-xs text-sm text-ink-400">{hint}</p>}
      {action}
    </div>
  );
}

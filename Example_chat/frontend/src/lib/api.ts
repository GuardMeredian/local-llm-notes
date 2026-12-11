/** HTTP-клиент + типы, зеркалящие pydantic-схемы бэкенда. */

export const API_URL = (import.meta.env.VITE_API_URL ?? "http://127.0.0.1:8642").replace(/\/+$/, "");

export const TOKEN_KEY = "cefira.token";

export type Role = "user" | "admin";

export interface UserBrief {
  id: number;
  username: string;
  display_name: string;
  avatar_emoji: string;
  avatar_color: string;
  is_online: boolean;
  role: Role;
}

export interface User extends UserBrief {
  bio: string;
  status_text: string;
  is_active: boolean;
  last_seen_at: string | null;
}

export type ChatKind = "general" | "group" | "dm";

export interface Message {
  id: number;
  chat_id: number;
  body: string;
  kind: "text" | "system";
  reply_to_id: number | null;
  edited_at: string | null;
  is_deleted: boolean;
  created_at: string;
  author: UserBrief | null;
}

export interface Chat {
  id: number;
  kind: ChatKind;
  name: string;
  topic: string;
  avatar_color: string;
  channel: string;
  is_active: boolean;
  created_by: number | null;
  members: UserBrief[];
  member_count: number;
  last_message: Message | null;
  unread: number;
  muted: boolean;
}

export interface MessagesPage {
  items: Message[];
  has_more: boolean;
}

export interface RealtimeConfig {
  url: string;
  token: string;
  user_id: number;
  presence_channel: string;
  presence_token: string;
  personal_channel: string;
  personal_token: string;
}

export interface SubscribeItem {
  chat_id: number;
  channel: string;
  token: string;
}

export interface Stats {
  users_total: number;
  users_online: number;
  chats_total: number;
  messages_total: number;
  messages_today: number;
  connections: number;
  top_chats: { id: number; name: string; kind: ChatKind; messages: number }[];
}

export const DEMO_ACCOUNTS = [
  { username: "admin", password: "admin123", name: "Анна Соколова", role: "админ" },
  { username: "ivan", password: "ivan123", name: "Иван Петров", role: "backend" },
  { username: "maria", password: "maria123", name: "Мария Иванова", role: "design" },
  { username: "petr", password: "petr123", name: "Пётр Смирнов", role: "frontend" },
  { username: "elena", password: "elena123", name: "Елена Кузнецова", role: "QA" },
];

export class ApiError extends Error {
  status: number;
  constructor(message: string, status: number) {
    super(message);
    this.status = status;
  }
}

export function getToken(): string | null {
  return localStorage.getItem(TOKEN_KEY);
}

export function setToken(token: string | null) {
  if (token) localStorage.setItem(TOKEN_KEY, token);
  else localStorage.removeItem(TOKEN_KEY);
}

type Query = Record<string, string | number | boolean | undefined | null>;

function withQuery(path: string, query?: Query) {
  if (!query) return path;
  const usp = new URLSearchParams();
  for (const [k, v] of Object.entries(query)) {
    if (v !== undefined && v !== null && v !== "") usp.set(k, String(v));
  }
  const qs = usp.toString();
  return qs ? `${path}?${qs}` : path;
}

async function http<T>(path: string, options: { method?: string; body?: unknown; query?: Query; signal?: AbortSignal } = {}): Promise<T> {
  const headers: Record<string, string> = { Accept: "application/json" };
  const token = getToken();
  if (token) headers.Authorization = `Bearer ${token}`;
  if (options.body !== undefined) headers["Content-Type"] = "application/json";

  let response: Response;
  try {
    response = await fetch(API_URL + withQuery(path, options.query), {
      method: options.method ?? "GET",
      headers,
      body: options.body === undefined ? undefined : JSON.stringify(options.body),
      signal: options.signal,
    });
  } catch (error) {
    if ((error as Error)?.name === "AbortError") throw error;
    throw new ApiError("Сервер недоступен. Проверьте, что запущен API.", 0);
  }

  if (response.status === 204) return undefined as T;

  const text = await response.text();
  let payload: unknown = null;
  if (text) {
    try {
      payload = JSON.parse(text);
    } catch {
      payload = { detail: text.slice(0, 200) };
    }
  }

  if (!response.ok) {
    const detail = (payload as { detail?: unknown } | null)?.detail;
    const message =
      typeof detail === "string"
        ? detail
        : Array.isArray(detail)
          ? ((detail[0] as { msg?: string })?.msg ?? "Проверьте введённые данные")
          : `Ошибка ${response.status}`;
    throw new ApiError(message, response.status);
  }
  return payload as T;
}

export const api = {
  // -------- auth
  login: (username: string, password: string) =>
    http<{ access_token: string; user: User }>("/api/auth/login", { method: "POST", body: { username, password } }),
  register: (data: { username: string; display_name: string; password: string; avatar_emoji: string }) =>
    http<{ access_token: string; user: User }>("/api/auth/register", { method: "POST", body: data }),
  me: () => http<User>("/api/auth/me"),
  updateProfile: (data: Partial<Pick<User, "display_name" | "bio" | "status_text" | "avatar_emoji" | "avatar_color">>) =>
    http<User>("/api/auth/me", { method: "PATCH", body: data }),
  logout: () => http<{ ok: boolean }>("/api/auth/logout", { method: "POST" }),

  // -------- chats
  chats: () => http<Chat[]>("/api/chats"),
  createChat: (data: { name: string; topic?: string; member_ids?: number[]; avatar_color?: string }) =>
    http<Chat>("/api/chats", { method: "POST", body: data }),
  chat: (id: number) => http<Chat>(`/api/chats/${id}`),
  leaveChat: (id: number) => http<{ ok: boolean }>(`/api/chats/${id}`, { method: "DELETE" }),
  addMembers: (id: number, user_ids: number[]) =>
    http<Chat>(`/api/chats/${id}/members`, { method: "POST", body: { user_ids } }),
  mute: (id: number, muted: boolean) =>
    http<{ ok: boolean; muted: boolean }>(`/api/chats/${id}/mute?muted=${muted}`, { method: "PUT" }),
  openDialog: (userId: number) => http<Chat>(`/api/users/${userId}/dialog`, { method: "POST" }),

  // -------- messages
  messages: (chatId: number, query?: { before_id?: number; limit?: number; q?: string }) =>
    http<MessagesPage>(`/api/chats/${chatId}/messages`, { query }),
  sendMessage: (chatId: number, body: string, reply_to_id?: number | null) =>
    http<Message>(`/api/chats/${chatId}/messages`, { method: "POST", body: { body, reply_to_id } }),
  editMessage: (id: number, body: string) => http<Message>(`/api/messages/${id}`, { method: "PATCH", body: { body } }),
  deleteMessage: (id: number) => http<{ ok: boolean }>(`/api/messages/${id}`, { method: "DELETE" }),
  markRead: (chatId: number) => http<{ ok: boolean }>(`/api/chats/${chatId}/read`, { method: "POST" }),
  chatReaders: (chatId: number) =>
    http<
      {
        user_id: number;
        username: string;
        display_name: string;
        avatar_emoji: string;
        avatar_color: string;
        last_read_at: string;
      }[]
    >(`/api/chats/${chatId}/readers`),
  typing: (chatId: number, typing: boolean) =>
    http<{ ok: boolean }>(`/api/chats/${chatId}/typing?typing=${typing}`, { method: "POST" }),

  // -------- users
  users: (q?: string) => http<UserBrief[]>("/api/users", { query: { q } }),
  user: (id: number) => http<User>(`/api/users/${id}`),

  // -------- realtime
  realtimeConfig: () => http<RealtimeConfig>("/api/realtime/config"),
  subscribeTokens: (chat_ids: number[]) =>
    http<{ items: SubscribeItem[]; denied?: number[] }>("/api/realtime/subscribe", { method: "POST", body: { chat_ids } }),
  heartbeat: (online = true) => http<{ ok: boolean }>(`/api/realtime/heartbeat?online=${online}`, { method: "POST" }),

  // -------- admin
  admin: {
    stats: () => http<Stats>("/api/admin/stats"),
    users: (q?: string) => http<User[]>("/api/admin/users", { query: { q } }),
    patchUser: (id: number, data: { role?: Role; is_active?: boolean; display_name?: string; password?: string }) =>
      http<User>(`/api/admin/users/${id}`, { method: "PATCH", body: data }),
    deleteUser: (id: number) => http<{ ok: boolean }>(`/api/admin/users/${id}`, { method: "DELETE" }),
    chats: () => http<Chat[]>("/api/admin/chats"),
    patchChat: (id: number, query: { is_active?: boolean; name?: string; topic?: string }) =>
      http<Chat>(`/api/admin/chats/${id}`, { method: "PATCH", query }),
    deleteChat: (id: number) => http<{ ok: boolean }>(`/api/admin/chats/${id}`, { method: "DELETE" }),
    messages: (query?: { chat_id?: number; q?: string; limit?: number }) => http<Message[]>("/api/admin/messages", { query }),
    deleteMessage: (id: number) => http<{ ok: boolean }>(`/api/messages/${id}`, { method: "DELETE" }),
    broadcast: (body: string, chat_id?: number) =>
      http<Message>("/api/admin/broadcast", { method: "POST", body: { body, chat_id } }),
  },
};

import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api, type Chat, type Message, type User, type UserBrief } from "./api";

export const keys = {
  chats: ["chats"] as const,
  chat: (id: number) => ["chat", id] as const,
  messages: (id: number) => ["messages", id] as const,
  readers: (id: number) => ["readers", id] as const,
  users: (q: string) => ["users", q] as const,
  adminStats: ["admin", "stats"] as const,
  adminUsers: (q: string) => ["admin", "users", q] as const,
  adminChats: ["admin", "chats"] as const,
  adminMessages: (chatId: number, q: string) => ["admin", "messages", chatId, q] as const,
};

export interface ReaderInfo {
  user_id: number;
  username: string;
  display_name: string;
  avatar_emoji: string;
  avatar_color: string;
  last_read_at: string;
}

export function useChats(enabled = true) {
  return useQuery({
    queryKey: keys.chats,
    queryFn: () => api.chats(),
    refetchOnWindowFocus: true,
    enabled,
  });
}

export function useChat(chatId: number | null) {
  return useQuery({
    queryKey: keys.chat(chatId ?? 0),
    queryFn: () => api.chat(chatId as number),
    enabled: !!chatId,
  });
}

export function useMessages(chatId: number | null) {
  return useQuery({
    queryKey: keys.messages(chatId ?? 0),
    queryFn: () => api.messages(chatId as number, { limit: 50 }),
    enabled: !!chatId,
    placeholderData: (previous) => previous,
  });
}

export function useLoadOlder(chatId: number) {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: async (beforeId: number) => api.messages(chatId, { before_id: beforeId, limit: 50 }),
    onSuccess: (page) => {
      queryClient.setQueryData(keys.messages(chatId), (current: typeof page) => {
        if (!current) return page;
        const seen = new Set(current.items.map((item) => item.id));
        return {
          items: [...page.items.filter((item) => !seen.has(item.id)), ...current.items],
          has_more: page.has_more,
        };
      });
    },
  });
}

export function useSearchMessages(chatId: number, query: string) {
  return useQuery({
    queryKey: [...keys.messages(chatId), "search", query],
    queryFn: () => api.messages(chatId, { q: query, limit: 60 }),
    enabled: query.trim().length > 1,
  });
}

export function useReaders(chatId: number | null) {
  return useQuery<ReaderInfo[]>({
    queryKey: keys.readers(chatId ?? 0),
    queryFn: () => api.chatReaders(chatId as number),
    enabled: !!chatId,
    staleTime: 15_000,
  });
}

export function useUsers(query: string, enabled = true) {
  return useQuery<UserBrief[]>({
    queryKey: keys.users(query),
    queryFn: () => api.users(query.trim()),
    enabled,
    staleTime: 10_000,
  });
}

export function useOpenDialog(onOpen: (chat: Chat) => void) {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: (userId: number) => api.openDialog(userId),
    onSuccess: (chat) => {
      queryClient.invalidateQueries({ queryKey: keys.chats });
      onOpen(chat);
    },
  });
}

export function useCreateChat(onOpen: (chat: Chat) => void) {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: (data: { name: string; topic: string; member_ids: number[] }) => api.createChat(data),
    onSuccess: (chat) => {
      queryClient.invalidateQueries({ queryKey: keys.chats });
      onOpen(chat);
    },
  });
}

export function useSendMessage(chatId: number) {
  const queryClient = useQueryClient();
  return useMutation({
    mutationFn: (payload: { body: string; reply_to_id?: number | null }) =>
      api.sendMessage(chatId, payload.body, payload.reply_to_id),
    onSuccess: (message: Message) => {
      queryClient.setQueryData(keys.messages(chatId), (current: { items: Message[]; has_more: boolean } | undefined) => {
        if (!current) return { items: [message], has_more: false };
        if (current.items.some((item) => item.id === message.id)) return current;
        return { ...current, items: [...current.items, message] };
      });
      queryClient.setQueryData(keys.chats, (current: Chat[] | undefined) => {
        if (!current) return current;
        const next = current.map((chat) => (chat.id === chatId ? { ...chat, last_message: message } : chat));
        next.sort((a, b) => (b.last_message?.id ?? 0) - (a.last_message?.id ?? 0));
        return next;
      });
    },
  });
}

export type { Chat, Message, User, UserBrief };

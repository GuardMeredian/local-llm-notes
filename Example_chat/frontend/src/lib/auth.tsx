import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { api, getToken, setToken, type User } from "./api";

interface AuthValue {
  user: User | null;
  ready: boolean;
  loggingIn: boolean;
  error: string | null;
  login: (username: string, password: string) => Promise<boolean>;
  register: (data: { username: string; display_name: string; password: string; avatar_emoji: string }) => Promise<boolean>;
  logout: () => Promise<void>;
  patchUser: (user: User) => void;
  clearError: () => void;
}

const AuthContext = createContext<AuthValue | null>(null);

export function AuthProvider({ children }: { children: ReactNode }) {
  const [user, setUser] = useState<User | null>(null);
  const [ready, setReady] = useState(false);
  const [loggingIn, setLoggingIn] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const mounted = useRef(true);

  useEffect(() => {
    mounted.current = true;
    return () => {
      mounted.current = false;
    };
  }, []);

  // Восстанавливаем сессию из сохранённого токена.
  useEffect(() => {
    let cancelled = false;
    (async () => {
      if (!getToken()) {
        if (!cancelled) setReady(true);
        return;
      }
      try {
        const me = await api.me();
        if (!cancelled) setUser(me);
      } catch {
        setToken(null);
      } finally {
        if (!cancelled) setReady(true);
      }
    })();
    return () => {
      cancelled = true;
    };
  }, []);

  const login = useCallback(async (username: string, password: string) => {
    setLoggingIn(true);
    setError(null);
    try {
      const result = await api.login(username, password);
      setToken(result.access_token);
      setUser(result.user);
      return true;
    } catch (e) {
      setError((e as Error).message);
      return false;
    } finally {
      setLoggingIn(false);
    }
  }, []);

  const register = useCallback(
    async (data: { username: string; display_name: string; password: string; avatar_emoji: string }) => {
      setLoggingIn(true);
      setError(null);
      try {
        const result = await api.register(data);
        setToken(result.access_token);
        setUser(result.user);
        return true;
      } catch (e) {
        setError((e as Error).message);
        return false;
      } finally {
        setLoggingIn(false);
      }
    },
    [],
  );

  const logout = useCallback(async () => {
    try {
      await api.logout();
    } catch {
      /* сеть могла уйти — токен снимаем в любом случае */
    }
    setToken(null);
    setUser(null);
  }, []);

  const value = useMemo<AuthValue>(
    () => ({ user, ready, loggingIn, error, login, register, logout, patchUser: setUser, clearError: () => setError(null) }),
    [user, ready, loggingIn, error, login, register, logout],
  );

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}

export function useAuth() {
  const context = useContext(AuthContext);
  if (!context) throw new Error("useAuth вне AuthProvider");
  return context;
}

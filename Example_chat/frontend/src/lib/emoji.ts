/** Автозамена :shortcode: → эмодзи + аккуратное разбиение текста на части. */

export const SHORTCODES: Record<string, string> = {
  smile: "😄",
  grin: "😁",
  laughing: "😆",
  satisfied: "😌",
  blush: "😊",
  wink: "😉",
  heart_eyes: "😍",
  kissing_heart: "😘",
  thinking: "🤔",
  neutral_face: "😐",
  confused: "😕",
  cry: "😢",
  sob: "😭",
  rage: "😡",
  smiley: "🙂",
  sweat_smile: "😅",
  rofl: "🤣",
  upside_down: "🙃",
  zipper_mouth: "🤐",
  mask: "😷",
  nerd: "🤓",
  star_struck: "🤩",
  partying: "🥳",
  shushing: "🤫",
  eyeballs: "🙄",
  grimacing: "😬",
  relieved: "😮‍💨",
  poop: "💩",
  clap: "👏",
  pray: "🙏",
  muscle: "💪",
  point_right: "👉",
  ok_hand: "👌",
  peace: "✌️",
  thumbs_up: "👍",
  thumbs_down: "👎",
  wave: "👋",
  handshake: "🤝",
  brain: "🧠",
  eyes: "👀",
  fire: "🔥",
  sparkles: "✨",
  star: "⭐",
  lightning: "⚡",
  boom: "💥",
  dizzy: "💫",
  heart: "❤️",
  broken_heart: "💔",
  gift_heart: "💝",
  cool: "😎",
  coffee: "☕",
  beer: "🍺",
  pizza: "🍕",
  cake: "🍰",
  rocket: "🚀",
  car: "🚗",
  plane: "✈️",
  bulb: "💡",
  books: "📚",
  memo: "📝",
  calendar: "📅",
  clock: "🕒",
  check: "✅",
  cross: "❌",
  question: "❓",
  exclamation: "❗",
  warning: "⚠️",
  trophy: "🏆",
  target: "🎯",
  dice: "🎲",
  gamepad: "🎮",
  headphones: "🎧",
  music: "🎵",
  art: "🎨",
  bug: "🐛",
  wrench: "🔧",
  hammer: "🔨",
  lock: "🔒",
  key: "🔑",
  mag: "🔍",
  link: "🔗",
  sun: "☀️",
  moon: "🌙",
  cloud: "☁️",
  rainbow: "🌈",
  snowflake: "❄️",
  plant: "🌱",
  dog: "🐶",
  cat: "🐱",
  fox: "🦊",
  panda: "🐼",
  unicorn: "🦄",
  "100": "💯",
};

export function expandShortcodes(text: string) {
  return text.replace(/:([a-z0-9_+]+):/gi, (match, name: string) => SHORTCODES[name.toLowerCase()] ?? match);
}

export type Token =
  | { type: "text"; value: string }
  | { type: "link"; value: string }
  | { type: "mention"; value: string };

const LINK_RE = /(https?:\/\/[^\s<]+|www\.[^\s<]+)/gi;
const MENTION_RE = /@([a-zA-Z0-9_.-]{3,24})/g;

/** Разбивает сообщение на текст / ссылки / упоминания — без dangerouslySetInnerHTML. */
export function tokenize(text: string): Token[] {
  const expanded = expandShortcodes(text);
  const tokens: Token[] = [];
  let cursor = 0;

  const combined = new RegExp(`${LINK_RE.source}|${MENTION_RE.source}`, "gi");
  for (const match of expanded.matchAll(combined)) {
    const index = match.index ?? 0;
    if (index > cursor) tokens.push({ type: "text", value: expanded.slice(cursor, index) });
    if (/^@/.test(match[0])) tokens.push({ type: "mention", value: match[0] });
    else tokens.push({ type: "link", value: match[0] });
    cursor = index + match[0].length;
  }
  if (cursor < expanded.length) tokens.push({ type: "text", value: expanded.slice(cursor) });
  return tokens;
}

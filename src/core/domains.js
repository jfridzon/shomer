// Domains: turning what people type or what a browser reports into a bare registrable host.
// Shared by the service, the desktop UI and the phone app, so it has no Node or DOM imports.

const KNOWN = {
  'youtube.com': 'YouTube', 'tiktok.com': 'TikTok', 'instagram.com': 'Instagram', 'reddit.com': 'Reddit',
  'x.com': 'X', 'twitter.com': 'X', 'facebook.com': 'Facebook', 'netflix.com': 'Netflix', 'hulu.com': 'Hulu',
  'twitch.tv': 'Twitch', 'pinterest.com': 'Pinterest', 'amazon.com': 'Amazon', 'linkedin.com': 'LinkedIn',
  'discord.com': 'Discord', 'cnn.com': 'CNN', 'nytimes.com': 'NYTimes', 'bbc.com': 'BBC', 'espn.com': 'ESPN',
  'roblox.com': 'Roblox', 'chess.com': 'Chess.com', 'news.ycombinator.com': 'Hacker News', 'ebay.com': 'eBay',
  'spotify.com': 'Spotify', 'wikipedia.org': 'Wikipedia', 'store.steampowered.com': 'Steam', 'draftkings.com': 'DraftKings',
  'disneyplus.com': 'Disney+', 'max.com': 'Max', 'primevideo.com': 'Prime Video', 'snapchat.com': 'Snapchat',
  'tumblr.com': 'Tumblr', 'threads.net': 'Threads', 'bsky.app': 'Bluesky', 'kick.com': 'Kick',
};

const LABEL = /^(?!-)[a-z0-9-]{1,63}(?<!-)$/;

/** Host of a URL, or of a bare "site.com/path" string. Lowercase, no trailing dot. */
export function hostOf(input) {
  if (typeof input !== 'string') return null;
  let s = input.trim();
  if (!s) return null;
  if (!/^[a-z][a-z0-9+.-]*:\/\//i.test(s)) s = 'http://' + s;
  try {
    const u = new URL(s);
    if (!/^https?:$/.test(u.protocol)) return null;
    const h = u.hostname.replace(/\.$/, '').toLowerCase();
    return h || null;
  } catch { return null; }
}

/** What a rule stores: "https://www.Netflix.com/browse" -> "netflix.com". Null when it is not a public domain. */
export function normalizeDomain(input) {
  let h = hostOf(input);
  if (!h) return null;
  if (/^\d+\.\d+\.\d+\.\d+$/.test(h) || h.includes(':') || h === 'localhost') return null;
  h = h.replace(/^(www\d?|m|mobile)\./, '');
  const labels = h.split('.');
  if (labels.length < 2 || !labels.every(l => LABEL.test(l))) return null;
  if (!/^(xn--[a-z0-9-]+|[a-z]{2,63})$/.test(labels[labels.length - 1])) return null;
  return h;
}

/** True when host is the domain itself or one of its subdomains. */
export function matches(host, domain) {
  if (!host || !domain) return false;
  return host === domain || host.endsWith('.' + domain);
}

/** True when URL is a YouTube Shorts or /source/ path (not general youtube.com). */
export function isShortsURL(input) {
  if (typeof input !== 'string') return false;
  const h = hostOf(input);
  if (!h || !matches(h, 'youtube.com')) return false;
  return /\/(shorts|source)(\/|$|\?|#)/i.test(input);
}

/** "netflix.com" -> "Netflix"; unknown domains get their first label, capitalized. */
export function siteName(domain) {
  if (KNOWN[domain]) return KNOWN[domain];
  const first = domain.split('.')[0];
  return first.charAt(0).toUpperCase() + first.slice(1);
}

// Suggestions only; nothing is limited unless the person picks it.
export const POPULAR = ['youtube.com', 'tiktok.com', 'instagram.com', 'reddit.com', 'x.com', 'facebook.com', 'netflix.com',
  'twitch.tv', 'disneyplus.com', 'espn.com', 'linkedin.com'];

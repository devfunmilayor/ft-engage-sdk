import type { ChatTheme, ChatPalette } from '../chat/types.ts';

const vars = (p: ChatPalette) =>
  `--accent: ${p.accent}; --on-accent: ${p.onAccent}; --header: ${p.header}; --on-header: ${p.onHeader}; --mine: ${p.mine}; --on-mine: ${p.onMine};` +
  ` --card: ${p.theirs}; --ink: ${p.onTheirs}; --muted: ${p.muted}; --bg: ${p.background}; --tick: ${p.tick}; --link: ${p.link};`;
const SAFE = /^#[0-9a-fA-F]{6}$/;
const valid = (p: ChatPalette | undefined): p is ChatPalette => !!p && Object.values(p).every((v) => typeof v === 'string' && SAFE.test(v));

/**
 * The widget's look: FT.Engage's own, in the company's colours. With the server's palette every colour comes from it
 * (contrast already checked); from older servers the accent is mixed in as before.
 */
export const css = (theme: Pick<ChatTheme, 'accent' | 'colors'>) => {
  const accent = theme.accent && SAFE.test(theme.accent) ? theme.accent : '#0e7c66';
  const light = valid(theme.colors?.light) ? vars(theme.colors!.light) : '';
  const dark = valid(theme.colors?.dark) ? vars(theme.colors!.dark) : '';
  return `
:host { all: initial; --accent: ${accent}; --on-accent: #fff; --header: var(--accent); --on-header: #fff; --ink: #0a0b0e; --muted: #5a606b; --faint: #9aa0aa; --line: #e6e8ec; --bg: #f5f6f8; --card: #fff;
  --mine: color-mix(in srgb, var(--accent) 14%, var(--card)); --on-mine: var(--ink); --tick: var(--accent); --link: var(--accent); ${light}
  --spring: linear(0, 0.009, 0.035 2.1%, 0.141 4.4%, 0.723 12.9%, 0.938 16.7%, 1.017 20.6%, 1.046 24.7%, 1.038 30.3%, 1.004 42.5%, 0.997 53.2%, 1);
  font-family: "Outfit", ui-sans-serif, system-ui, -apple-system, "Segoe UI", sans-serif; color: var(--ink); }
@media (prefers-color-scheme: dark) { :host { --ink: #f2f3f5; --muted: #a7adb8; --faint: #6b717c; --line: #23262d; --bg: #0e1014; --card: #16181d; ${dark} } }
* { box-sizing: border-box; }
:not(.panel)[hidden] { display: none !important; }
button { font: inherit; color: inherit; background: none; border: 0; cursor: pointer; }
.launcher { position: fixed; right: 20px; bottom: 20px; width: 60px; height: 60px; border-radius: 30px; background: var(--accent); color: var(--on-accent);
  box-shadow: 0 10px 30px rgb(0 0 0 / .18); display: grid; place-items: center; transition: transform .35s var(--spring); z-index: 2147483000; }
.launcher:hover { transform: scale(1.06); } .launcher:active { transform: scale(.94); }
.launcher .dot { position: absolute; top: 2px; right: 2px; min-width: 20px; height: 20px; padding: 0 6px; border-radius: 10px; background: #e5484d; color: #fff; font-size: 12px; font-weight: 600; display: grid; place-items: center; }
.panel { position: fixed; right: 20px; bottom: 92px; width: min(400px, calc(100vw - 24px)); height: min(640px, calc(100vh - 120px)); background: var(--bg);
  border-radius: 22px; box-shadow: 0 24px 64px rgb(0 0 0 / .22); display: flex; flex-direction: column; overflow: hidden; z-index: 2147483000;
  transform-origin: bottom right; transition: transform .45s var(--spring), opacity .2s ease; }
.panel[hidden] { display: flex; transform: scale(.6) translateY(30px); opacity: 0; pointer-events: none; }
@media (max-width: 520px) { .panel { right: 0; bottom: 0; width: 100vw; height: 100dvh; border-radius: 0; } }
header { background: var(--header); color: var(--on-header); padding: 14px 16px; display: flex; align-items: center; gap: 10px; }
header .avatar { width: 36px; height: 36px; border-radius: 18px; background: color-mix(in srgb, var(--on-header) 22%, transparent); position: relative; flex: none; display: grid; place-items: center; font-weight: 700; overflow: hidden; }
header .avatar img { width: 100%; height: 100%; object-fit: cover; }
header .who { flex: 1; min-width: 0; } header .name { font-weight: 700; font-size: 15px; } header .sub { font-size: 12.5px; opacity: .85; display: flex; gap: 6px; align-items: center; }
header .online { width: 8px; height: 8px; border-radius: 4px; background: #3dd68c; }
header button { color: var(--on-header); width: 34px; height: 34px; border-radius: 17px; display: grid; place-items: center; } header button:hover { background: rgb(255 255 255 / .16); }
.banner { font-size: 12.5px; padding: 8px 14px; text-align: center; background: #fff4d6; color: #6b4e00; }
.banner.ok { background: #dff6e9; color: #0d5b35; }
.banner.bad { background: #feecea; color: #b42318; cursor: pointer; }
.list { flex: 1; overflow-y: auto; padding: 12px 12px 6px; display: flex; flex-direction: column; gap: 2px; scroll-behavior: smooth;
  background-image: radial-gradient(var(--line) 1px, transparent 1.2px); background-size: 22px 22px; }
.chip { align-self: center; margin: 8px 0; padding: 5px 11px; border-radius: 999px; background: var(--card); border: 1px solid var(--line); font-size: 12px; color: var(--muted); max-width: 85%; text-align: center; }
.chip.warn { color: #b45309; }
.row { display: flex; align-items: center; gap: 4px; position: relative; } .row.mine { justify-content: flex-end; }
.row.first { margin-top: 8px; }
.bubble { max-width: 78%; padding: 7px 10px 5px; border-radius: 16px; background: var(--card); border: 1px solid var(--line); font-size: 14.5px; line-height: 1.38; position: relative;
  animation: rise .28s var(--spring) both; overflow-wrap: anywhere; white-space: pre-wrap; }
.mine .bubble { background: var(--mine); color: var(--on-mine); border-color: transparent; }
.first .bubble { border-top-left-radius: 4px; } .mine.first .bubble { border-top-left-radius: 16px; border-top-right-radius: 4px; }
.bubble.flash { animation: flash 1.2s ease; }
@keyframes rise { from { opacity: 0; transform: translateY(10px) scale(.96); } }
@keyframes flash { 30% { background: #fde68a; } }
.author { font-size: 12px; font-weight: 700; color: var(--link); margin-bottom: 2px; }
.meta { float: right; margin: 6px 0 -2px 10px; font-size: 11px; color: var(--faint); display: inline-flex; gap: 3px; align-items: center; white-space: nowrap; }
.tick { width: 16px; height: 11px; } .tick.read { color: var(--tick); }
.quote { border-left: 3px solid var(--accent); background: rgb(0 0 0 / .045); border-radius: 8px; padding: 5px 8px; margin-bottom: 5px; font-size: 12.5px; color: var(--muted); cursor: pointer; white-space: normal; }
.quote b { display: block; color: var(--link); font-size: 12px; }
.reply-btn { opacity: 0; transition: opacity .15s; width: 28px; height: 28px; border-radius: 14px; display: grid; place-items: center; color: var(--muted); }
.row:hover .reply-btn, .reply-btn:focus-visible { opacity: 1; }
@media (hover: none) { .reply-btn { opacity: .7; } }
.picker { position: absolute; bottom: calc(100% - 4px); left: 40px; z-index: 3; display: flex; gap: 2px; padding: 4px; border: 1px solid var(--line); border-radius: 999px; background: var(--card); box-shadow: 0 10px 26px rgb(0 0 0 / .18); }
.picker[hidden] { display: none; } .mine .picker { left: auto; right: 8px; }
.picker button { width: 40px; height: 40px; border-radius: 20px; font-size: 20px; } .picker button:hover, .picker button[aria-pressed="true"] { background: var(--line); }
.reactions { clear: both; display: flex; gap: 4px; margin-top: 4px; }
.reaction { display: inline-grid; place-items: center; min-width: 30px; height: 26px; padding: 0 6px; border: 1px solid var(--line); border-radius: 13px; background: var(--card); color: var(--ink); font-size: 14px; }
.reaction.own { border-color: var(--accent); } button.reaction { min-height: 30px; cursor: pointer; }
.img { display: block; border-radius: 12px; max-width: 240px; max-height: 300px; object-fit: cover; background: var(--line) center/cover; cursor: zoom-in; margin-bottom: 3px; }
.voice { display: flex; align-items: center; gap: 8px; min-width: 210px; }
.voice .play { width: 34px; height: 34px; border-radius: 17px; background: var(--accent); color: var(--on-accent); display: grid; place-items: center; flex: none; }
.voice .wave { display: flex; align-items: center; gap: 2px; height: 28px; flex: 1; }
.voice .wave i { flex: 1; border-radius: 2px; background: var(--faint); transition: background .1s; } .voice .wave i.on { background: var(--accent); }
.voice .speed { font-size: 12px; font-weight: 700; color: var(--muted); width: 28px; }
.file { display: flex; gap: 8px; align-items: center; padding: 8px; border-radius: 10px; background: rgb(0 0 0 / .045); color: inherit; text-decoration: none; }
.typing { display: inline-flex; gap: 4px; padding: 12px 14px; background: var(--card); border: 1px solid var(--line); border-radius: 16px; align-self: flex-start; margin-top: 8px; }
.typing i { width: 6px; height: 6px; border-radius: 3px; background: var(--faint); animation: bob 1.1s infinite; } .typing i:nth-child(2) { animation-delay: .15s; } .typing i:nth-child(3) { animation-delay: .3s; }
@keyframes bob { 30% { transform: translateY(-4px); background: var(--muted); } }
.composer { padding: 8px 10px 10px; display: flex; flex-direction: column; gap: 6px; background: var(--bg); }
.composer .replying { display: flex; align-items: center; gap: 6px; animation: rise .25s var(--spring); } .composer .replying .quote { flex: 1; margin: 0; }
.composer .bar { display: flex; align-items: flex-end; gap: 6px; }
.composer textarea { flex: 1; resize: none; max-height: 120px; min-height: 44px; padding: 11px 14px; border-radius: 22px; border: 1px solid var(--line); background: var(--card); color: var(--ink); font: inherit; font-size: 14.5px; outline: none; }
.composer textarea:focus { border-color: var(--accent); }
.icon { width: 44px; height: 44px; border-radius: 22px; display: grid; place-items: center; color: var(--muted); flex: none; } .icon:hover { background: rgb(0 0 0 / .05); }
.primary { width: 44px; height: 44px; border-radius: 22px; background: var(--accent); color: var(--on-accent); display: grid; place-items: center; flex: none; transition: transform .35s var(--spring); }
.primary:active { transform: scale(.9); } .primary svg { transition: transform .3s var(--spring); }
.recording { display: flex; align-items: center; gap: 10px; flex: 1; height: 44px; padding: 0 8px; border-radius: 22px; background: var(--card); border: 1px solid var(--line); }
.recording .red { width: 10px; height: 10px; border-radius: 5px; background: #e5484d; animation: pulse 1s infinite alternate; }
@keyframes pulse { to { opacity: .3; } }
.recording .levels { flex: 1; display: flex; gap: 2px; align-items: center; justify-content: flex-end; height: 26px; } .recording .levels i { width: 3px; border-radius: 2px; background: var(--accent); }
.locked { display: flex; flex-direction: column; gap: 8px; align-items: center; padding: 12px; font-size: 13.5px; color: var(--muted); text-align: center; }
.cta { padding: 10px 18px; border-radius: 999px; background: var(--ink); color: var(--bg); font-weight: 600; }
.sheet { position: absolute; inset: auto 0 0 0; background: var(--card); border-radius: 22px 22px 0 0; padding: 18px 18px 22px; box-shadow: 0 -12px 40px rgb(0 0 0 / .16);
  transform: translateY(100%); transition: transform .5s var(--spring); } .sheet.open { transform: none; }
.sheet h3 { margin: 0 0 4px; font-size: 17px; } .sheet p { margin: 0 0 14px; color: var(--muted); font-size: 13.5px; }
.faces { display: flex; justify-content: space-between; } .faces button { width: 58px; height: 58px; border-radius: 29px; display: grid; place-items: center; transition: transform .4s var(--spring), opacity .2s, filter .2s; }
.faces img, .faces span { width: 48px; height: 48px; font-size: 40px; line-height: 48px; } .faces.chosen button { opacity: .35; filter: grayscale(.6); } .faces button.on { opacity: 1; filter: none; transform: scale(1.28); }
.word { text-align: center; font-weight: 600; margin: 10px 0; min-height: 20px; }
.sheet textarea { width: 100%; min-height: 70px; border-radius: 14px; border: 1px solid var(--line); padding: 10px; font: inherit; background: var(--bg); color: var(--ink); }
.sheet .actions { display: flex; justify-content: flex-end; gap: 8px; margin-top: 10px; }
.viewer { position: fixed; inset: 0; background: rgb(0 0 0 / .88); display: grid; place-items: center; z-index: 2147483001; animation: rise .25s ease; } .viewer img { max-width: 94vw; max-height: 90vh; border-radius: 8px; }
.empty { margin: auto; text-align: center; color: var(--muted); padding: 24px; } .empty b { display: block; color: var(--ink); font-size: 16px; margin-bottom: 4px; }
header .online { position: absolute; right: -1px; bottom: -1px; border: 2px solid var(--header); width: 11px; height: 11px; border-radius: 6px; }
.ai { display: inline-grid; place-items: center; width: 14px; height: 14px; } .ai svg { width: 13px; height: 13px; }
.rep { width: 24px; height: 24px; border-radius: 12px; flex: none; align-self: flex-start; margin-top: 8px; background: var(--accent); color: var(--on-accent); display: grid; place-items: center; font-size: 11px; font-weight: 700; overflow: hidden; }
.rep img { width: 100%; height: 100%; object-fit: cover; } .rep.gap { visibility: hidden; margin-top: 0; }
.chip img { width: 18px; height: 18px; border-radius: 9px; vertical-align: -4px; margin-right: 6px; object-fit: cover; }
.menu { position: absolute; top: 56px; right: 10px; background: var(--card); color: var(--ink); border: 1px solid var(--line); border-radius: 14px; box-shadow: 0 12px 32px rgb(0 0 0 / .18); padding: 6px; z-index: 2; min-width: 210px; }
.menu label, .menu button { display: flex; align-items: center; gap: 10px; width: 100%; padding: 10px 12px; border-radius: 10px; font-size: 14px; cursor: pointer; } .menu label:hover, .menu button:hover { background: var(--bg); }
@media (prefers-reduced-motion: reduce) { * { animation: none !important; transition: none !important; } }
`;
};

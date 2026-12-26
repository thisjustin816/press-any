// The player's styles. They live in its shadow root, so they and the page's can't affect each other.
export const STYLES = `
:host { display: block; position: relative; overflow: hidden; }
:host(:fullscreen) { width: 100%; height: 100%; background: #000; }
[hidden] { display: none !important; }
.stage {
  position: absolute; inset: 0; overflow: hidden; outline: none;
  font: 500 16px/1.35 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif;
  touch-action: none; user-select: none; -webkit-user-select: none; -webkit-touch-callout: none;
  -webkit-tap-highlight-color: transparent;
  --body: linear-gradient(#d0cec8, #bdbbb5); --pressed: #bdbbb5;
  --ink: #282a63; --accent: #b02165; --lit: #ecebe8; --recess: #141416; --recess-accent: #7b1747;
  --rim: rgba(40, 42, 99, 0.35); --sheet: #f4f3f0; --row: #e3e1dc; --text: #1d1e2c;
}
.stage[data-theme="dark"] {
  --body: linear-gradient(#24272f, #17191f); --pressed: #17191f;
  --ink: #bcc0e8; --accent: #e26d9e; --lit: #3a3a40; --recess: #6f7396; --recess-accent: #9c3f68;
  --rim: rgba(188, 192, 232, 0.35); --sheet: #24272f; --row: #343843; --text: #f1f1f6;
}
canvas { position: absolute; display: block; }
.controller { inset: 0; width: 100%; height: 100%; display: none; }
.has-controls .controller { display: block; }
.logo {
  position: absolute; box-sizing: border-box; padding: 0 8px; border: 1px solid var(--rim); border-radius: 22px;
  background: var(--body); box-shadow: 0 3px 4px rgba(0, 0, 0, 0.4); cursor: pointer; touch-action: manipulation;
  display: grid; place-items: center; -webkit-appearance: none; appearance: none;
  left: calc(50% - 82px); bottom: 12px; width: 164px; height: 40px;
}
.logo svg { width: 100%; max-height: 28px; }
.logo:active { background: var(--pressed); box-shadow: 0 1px 4px rgba(0, 0, 0, 0.15); }
.logo:active svg { transform: translateY(1px); }
.logo:focus-visible, .menu button:focus-visible, .about a:focus-visible { outline: 3px solid var(--accent); outline-offset: 2px; }
.lit { fill: var(--lit); } .recess { fill: var(--recess); } .recess-accent { fill: var(--recess-accent); }
.ink { fill: var(--ink); } .accent { fill: var(--accent); }
.stage:not(.has-controls) .logo { opacity: 0; pointer-events: none; transition: opacity 0.2s; }
.stage:not(.has-controls).shows-logo .logo, .stage:not(.has-controls) .logo:focus-visible { opacity: 1; pointer-events: auto; }
.cover {
  position: absolute; box-sizing: border-box; padding: 16px; background: #16171d; color: #f1f1f6; text-align: center;
  display: flex; flex-direction: column; justify-content: center; gap: 12px; cursor: pointer;
}
.cover p { margin: 0; overflow-wrap: anywhere; }
.title { font-size: 24px; font-weight: 700; line-height: 1.2; }
.prompt { color: #bcc0e8; }
.notice {
  position: absolute; left: 50%; top: 12px; transform: translateX(-50%); box-sizing: border-box; width: max-content;
  max-width: calc(100% - 24px); margin: 0; padding: 10px 14px; border-radius: 12px; font-size: 14px;
  background: var(--sheet); color: var(--text); box-shadow: 0 3px 10px rgba(0, 0, 0, 0.4);
}
.menu {
  position: absolute; inset: 0; display: flex; overflow: auto; padding: 12px; box-sizing: border-box;
  background: rgba(0, 0, 0, 0.5); touch-action: pan-y;
}
.sheet {
  width: 100%; max-width: 280px; margin: auto; padding: 12px; box-sizing: border-box; border-radius: 18px;
  display: grid; gap: 6px; background: var(--sheet); color: var(--text); box-shadow: 0 6px 24px rgba(0, 0, 0, 0.45);
}
.sheet button {
  min-height: 44px; padding: 0 14px; border: 0; border-radius: 10px; background: var(--row); color: var(--text);
  font: inherit; text-align: start; cursor: pointer; -webkit-appearance: none; appearance: none;
}
.sheet button:hover { filter: brightness(1.06); }
.sheet [data-action="resume"], .sheet [data-action="confirm"] { background: #b02165; color: #fff; }
.confirm p { margin: 4px 4px 8px; }
.about { display: flex; justify-content: space-between; gap: 12px; margin: 6px 4px 2px; font-size: 14px; }
.about a { color: inherit; padding: 6px 0; }
@media (max-height: 420px) { .sheet:not(.confirm) { max-width: 440px; grid-template-columns: 1fr 1fr; } .about { grid-column: 1 / -1; } }
.safe-area {
  position: absolute; visibility: hidden; pointer-events: none;
  padding: env(safe-area-inset-top) env(safe-area-inset-right) env(safe-area-inset-bottom) env(safe-area-inset-left);
}
`;

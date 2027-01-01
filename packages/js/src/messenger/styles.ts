export const messengerCss = `
@media (max-width: 520px) { .panel:not([hidden]) + .launcher { display: none; } }
.msgr { flex: 1; min-height: 0; display: flex; flex-direction: column; background: var(--bg); position: relative; }
.pane { flex: 1; min-height: 0; display: flex; flex-direction: column; }
.panel.wide { width: min(880px, calc(100vw - 40px)); }
.panel.wide .msgr { display: grid; grid-template-columns: 340px minmax(0, 1fr); grid-template-rows: auto auto minmax(0, 1fr) auto; grid-template-areas: "ribbon ribbon" "banner banner" "side main" "tabs main"; }
.panel.wide .ribbon { grid-area: ribbon; } .panel.wide .banner { grid-area: banner; } .panel.wide .side { grid-area: side; } .panel.wide .pane:not(.side) { grid-area: main; border-left: 1px solid var(--line); } .panel.wide .tabs { grid-area: tabs; }
.panel.wide .dh:not(.always) .back { display: none; }
@media (max-width: 719px) { .grow { display: none !important; } }
.ph { display: flex; align-items: center; gap: 8px; padding: 14px 16px 8px; } .ph h2 { flex: 1; margin: 0; font-size: 20px; }
.ph button, .dh button { min-width: 40px; min-height: 40px; display: grid; place-items: center; border-radius: 10px; }
.ph .new { background: var(--accent); color: var(--on-accent); }
.dh { display: flex; align-items: center; gap: 8px; padding: 8px 10px; border-bottom: 1px solid var(--line); background: var(--card); }
.dh .who { flex: 1; min-width: 0; } .dh b { display: block; } .dh small { color: var(--muted); }
.search { margin: 0 14px 8px; min-height: 38px; border-radius: 10px; border: 0; background: var(--line); color: var(--ink); padding: 0 12px; font: inherit; }
.chips { display: flex; gap: 6px; padding: 0 12px 6px; overflow-x: auto; }
.chips button { min-height: 34px; padding: 0 14px; border: 1px solid var(--line); border-radius: 999px; font-size: 13.5px; }
.chips button[aria-pressed="true"] { background: var(--ink); border-color: var(--ink); color: var(--bg); }
.rows { flex: 1; overflow-y: auto; }
.group { padding: 10px 14px 4px; font-size: 12.5px; font-weight: 600; color: var(--muted); }
.item { display: flex; align-items: center; gap: 12px; width: 100%; padding: 10px 14px; text-align: left; }
.item:hover, .item[aria-current="true"] { background: color-mix(in srgb, var(--accent) 11%, var(--bg)); }
.item .av { width: 40px; height: 40px; border-radius: 20px; flex: none; display: grid; place-items: center; font-weight: 700; background: color-mix(in srgb, var(--accent) 14%, var(--bg)); color: var(--link); position: relative; }
.item .av.on::after { content: ""; position: absolute; right: 0; bottom: 0; width: 10px; height: 10px; border-radius: 5px; background: #22a861; border: 2px solid var(--bg); }
.item .tx { flex: 1; min-width: 0; text-align: left; } .item b, .item p { display: block; margin: 0; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.item p { font-size: 13.5px; color: var(--muted); } .item.missed b, .item.missed p { color: #c8322b; }
.item .side { display: flex; flex-direction: column; align-items: flex-end; gap: 4px; font-size: 12px; color: var(--muted); }
.badge { min-width: 18px; height: 18px; padding: 0 5px; border-radius: 9px; background: var(--accent); color: var(--on-accent); font-size: 11px; font-weight: 700; display: grid; place-items: center; }
.tabs { display: flex; border-top: 1px solid var(--line); background: var(--card); }
.tabs button { flex: 1; min-height: 54px; font-size: 12px; color: var(--muted); position: relative; }
.tabs button[aria-selected="true"] { color: var(--link); font-weight: 600; }
.tabs .badge { position: absolute; top: 6px; left: calc(50% + 10px); background: #c8322b; color: #fff; }
.blank { margin: auto; padding: 32px; text-align: center; color: var(--muted); } .blank b { display: block; color: var(--ink); font-size: 17px; margin-bottom: 6px; }
.primary-btn { min-height: 44px; padding: 0 18px; border-radius: 10px; background: var(--accent); color: var(--on-accent); font-weight: 600; }
.ghost-btn { min-height: 44px; padding: 0 18px; border-radius: 10px; border: 1px solid var(--line); }
.body { flex: 1; overflow-y: auto; padding: 18px 20px; } .body img { max-width: 100%; border-radius: 14px; }
.card { display: block; width: calc(100% - 28px); margin: 0 14px 12px; padding: 14px; border: 1px solid var(--line); border-radius: 14px; background: var(--card); text-align: left; }
.card.unread b::before { content: ""; display: inline-block; width: 8px; height: 8px; border-radius: 4px; background: var(--accent); margin-right: 8px; }
.card p { margin: 4px 0; color: var(--muted); }
.sheet { position: absolute; inset: 0; background: rgb(0 0 0 / .45); display: flex; align-items: flex-end; z-index: 5; }
.sheet > div { width: 100%; background: var(--card); border-radius: 20px 20px 0 0; padding: 20px; } .sheet p { color: var(--muted); }
.sheet .acts { display: flex; gap: 10px; } .sheet .acts button { flex: 1; }
.callscreen { position: absolute; inset: 0; z-index: 4; background: var(--bg); display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 14px; text-align: center; padding: 24px; }
.callscreen .acts { display: flex; gap: 14px; margin-top: 24px; }
.callscreen .hang { background: #c8322b; color: #fff; min-height: 48px; padding: 0 22px; border-radius: 24px; }
.ribbon { background: #13803f; color: #fff; padding: 9px 16px; text-align: left; }
.tour { position: absolute; inset: 0; z-index: 6; }
.tour .hole { position: absolute; border-radius: 14px; box-shadow: 0 0 0 2px #fff, 0 0 0 2000px #06100cb8; transition: all .35s cubic-bezier(.3,.8,.3,1); }
.tour .hole.none { width: 0; height: 0; left: 50%; top: 40%; box-shadow: 0 0 0 2000px #06100cb8; }
.coach { position: absolute; left: 50%; transform: translateX(-50%); width: min(320px, calc(100% - 24px)); background: var(--card); border-radius: 18px; overflow: hidden; box-shadow: 0 18px 50px #0006; }
.coach .demo { height: 118px; background: color-mix(in srgb, var(--accent) 11%, var(--card)); } .coach .demo svg { width: 100%; height: 100%; }
.coach .tx { padding: 12px 16px 14px; } .coach h3 { margin: 0; font-size: 18px; } .coach p { margin: 4px 0 12px; color: var(--muted); }
.prog { display: flex; gap: 4px; margin-bottom: 10px; } .prog i { height: 4px; flex: 1; border-radius: 2px; background: var(--line); overflow: hidden; }
.prog i.done { background: var(--accent); } .prog i.now::after { content: ""; display: block; height: 100%; background: var(--accent); transform-origin: left; animation: fill 5s linear forwards; }
.paused .prog i.now::after { animation-play-state: paused; }
.coach .row2 { display: flex; align-items: center; gap: 6px; } .coach .sp { flex: 1; }
.pop { animation: pop .5s cubic-bezier(.3,1.5,.5,1) both; transform-box: fill-box; transform-origin: center; }
.wig { animation: wig 1.2s ease-in-out infinite; transform-box: fill-box; transform-origin: center; }
.thread { position: relative; }
.menu { position: absolute; top: 52px; right: 8px; z-index: 3; display: flex; flex-direction: column; min-width: 190px; padding: 6px; border: 1px solid var(--line); border-radius: 12px; background: var(--card); box-shadow: 0 12px 30px rgb(0 0 0 / .18); }
.menu button { min-height: 44px; padding: 0 12px; text-align: left; border-radius: 8px; } .menu button:hover { background: var(--line); }
.finder { display: flex; align-items: center; gap: 8px; padding: 6px 10px; border-bottom: 1px solid var(--line); background: var(--card); }
.finder .find { flex: 1; min-width: 0; min-height: 40px; border: 0; border-radius: 10px; padding: 0 12px; background: var(--line); color: var(--ink); font: inherit; }
.finder small { color: var(--muted); white-space: nowrap; } .finder button { min-width: 40px; min-height: 40px; display: grid; place-items: center; }
.bubble mark { background: color-mix(in srgb, var(--accent) 30%, transparent); color: inherit; font-weight: 700; }
.earlier, .person { min-height: 44px; flex: none; color: var(--link); font-weight: 600; } .earlier { align-self: center; } .person { align-self: flex-start; margin: 8px 0 0; padding: 0 16px; border: 1px solid var(--accent); border-radius: 999px; }
.tstatus { flex: none; padding: 2px 9px; border-radius: 999px; font-size: 12px; font-weight: 600; color: var(--link); background: color-mix(in srgb, var(--accent) 14%, var(--bg)); }
.tstatus.done { color: var(--muted); background: var(--line); }
.tentry { display: flex; align-items: center; justify-content: space-between; min-height: 44px; flex: none; margin: 0 14px 8px; padding: 0 12px; border: 1px solid var(--line); border-radius: 10px; font-weight: 600; }
.steps { list-style: none; padding: 0; } .steps li { padding: 8px 0 8px 14px; border-left: 2px solid var(--accent); } .steps b { display: block; } .steps small { color: var(--muted); }
.callcard { align-self: flex-start; display: flex; align-items: center; gap: 12px; max-width: 340px; margin: 8px 0 0; padding: 10px 12px; border: 1px solid var(--line); border-radius: 14px; background: var(--card); }
.callcard .k { width: 40px; height: 40px; border-radius: 12px; flex: none; display: grid; place-items: center; color: var(--link); background: color-mix(in srgb, var(--accent) 14%, var(--card)); }
.callcard.alert .k { color: #c8322b; background: color-mix(in srgb, #c8322b 14%, var(--card)); }
.callcard .tx { flex: 1; min-width: 0; } .callcard b { display: block; } .callcard small { color: var(--muted); }
.callcard .call-back { min-height: 44px; color: var(--link); font-weight: 600; }
@keyframes fill { from { transform: scaleX(0); } }
@keyframes pop { from { opacity: 0; transform: scale(.6) translateY(8px); } }
@keyframes wig { 0%,60%,100% { transform: rotate(0); } 10%,30%,50% { transform: rotate(-12deg); } 20%,40% { transform: rotate(12deg); } }
@media (prefers-reduced-motion: reduce) { .pop, .wig, .prog i.now::after, .tour .hole { animation: none; transition: none; } }
`;

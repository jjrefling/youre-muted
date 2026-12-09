// You're Muted: a red border around Google Meet while your mic is muted.
//
// The border shows only when all of these hold:
//   1. you are in a call (a Leave call button exists), not in the lobby
//   2. Meet's own mic button is found
//   3. that button says you are muted
// If any of them is unclear, no border. A missing border while muted is the
// old annoyance. A border while your mic is live would be worse, so every
// doubt resolves to "no border".
//
// How loud the signal is comes from the level picked in the toolbar popup:
//   1  Low     8px border, one small flag at the top
//   2  Medium  14px border, a bigger top flag, a flag on each side
//   3  High    Medium, plus a red tint over the whole tab
//
// Separately, an amber border and SOUND OFF flag while you're in a call and the
// Meet tab is muted in Chrome itself, so you can't hear anyone. With the mic muted
// too, the amber border sits inside the red one.
//
// The tab's title also gets a marker while you are in a call: a muted
// speaker when muted, a microphone when live. You can read it from another
// tab, and the You're Muted Mac app reads it to draw its whole-screen border.
//
// The same file runs in two places:
//   - In a Meet tab it reads the call and reports it to background.js, which
//     sets the red badge on the toolbar icon.
//   - In any other tab, only after you turn on "Show it in my other tabs" in
//     the popup, it reads nothing from the page. It draws the same border
//     while background.js says you're muted in Meet.

(() => {
  'use strict';

  // Turning on "other tabs" injects this file into tabs that are already
  // open, so a tab could get it twice. The second copy stops here.
  if (globalThis.__youreMutedLoaded) return;
  globalThis.__youreMutedLoaded = true;

  const IN_MEET = location.hostname === 'meet.google.com';

  const POLL_MS = 500;
  const MIC_ICONS = new Set(['mic', 'mic_off', 'mic_none']);
  const LEAVE_ICONS = new Set(['call_end']);
  const LEVELS = ['1', '2', '3'];
  const MARK_MUTED = '\u{1F507} ';
  const MARK_LIVE = '\u{1F3A4} ';
  const ANY_MARK = /^(?:\u{1F507}|\u{1F3A4}) /u;

  // Meet draws many icons as Material ligatures: an <i> whose text is the
  // icon's name. Those names don't change with the interface language.
  function hasIcon(el, names) {
    for (const node of el.querySelectorAll('i, span')) {
      if (node.childElementCount === 0 && names.has(node.textContent.trim())) return true;
    }
    return false;
  }

  function inCall() {
    if (document.querySelector('button[aria-label*="Leave call" i], [role="button"][aria-label*="Leave call" i]')) {
      return true;
    }
    for (const button of document.querySelectorAll('button, [role="button"]')) {
      if (hasIcon(button, LEAVE_ICONS)) return true;
    }
    return false;
  }

  // The mic and camera buttons both carry data-is-muted, so the attribute
  // alone isn't enough. The mic button is named by its label (English) or by
  // its icon (any language). No guessing by position.
  function findMicButton() {
    const toggles = [...document.querySelectorAll('button[data-is-muted], [role="button"][data-is-muted]')];
    return (
      toggles.find((b) => /microphone/i.test(b.getAttribute('aria-label') || '')) ||
      toggles.find((b) => hasIcon(b, MIC_ICONS)) ||
      null
    );
  }

  // 'none' (not in a call), 'muted', 'live', or 'unknown' (in a call, but the
  // mic button is missing or its label and attribute disagree).
  function callState() {
    if (!inCall()) return 'none';
    const mic = findMicButton();
    if (!mic) return 'unknown';
    const flag = mic.getAttribute('data-is-muted');
    const label = mic.getAttribute('aria-label') || '';
    // "Turn off microphone" means the mic is live, "Turn on" means muted.
    // If the label disagrees with the attribute, trust neither.
    if (flag === 'true' && !/turn off microphone/i.test(label)) return 'muted';
    if (flag === 'false' && !/turn on microphone/i.test(label)) return 'live';
    return 'unknown';
  }

  function markTitle(state) {
    const bare = document.title.replace(ANY_MARK, '');
    const mark = state === 'muted' ? MARK_MUTED : state === 'live' ? MARK_LIVE : '';
    if (document.title !== mark + bare) document.title = mark + bare;
  }

  // ---- Overlay ------------------------------------------------------------

  let host = null;
  let level = '1';

  function buildOverlay() {
    host = document.createElement('div');
    host.id = 'youre-muted-overlay';
    host.setAttribute('aria-hidden', 'true');
    host.dataset.level = level;
    host.style.cssText =
      'position:fixed;inset:0;pointer-events:none;z-index:2147483647;display:none;';
    const root = host.attachShadow({ mode: 'closed' });
    root.innerHTML = `
      <style>
        .tint {
          position: absolute;
          inset: 0;
          background: rgba(234, 67, 53, 0.28);
          display: none;
        }
        .frame {
          position: absolute;
          inset: 0;
          box-sizing: border-box;
          border: 8px solid #ea4335;
          border-radius: 4px;
        }
        .flag {
          position: absolute;
          background: #ea4335;
          color: #fff;
          font: 700 13px/1 "Google Sans", Roboto, Arial, sans-serif;
          letter-spacing: 0.12em;
          white-space: nowrap;
        }
        .top {
          top: 0;
          left: 50%;
          transform: translateX(-50%);
          padding: 6px 16px 8px;
          border-radius: 0 0 10px 10px;
        }
        .left, .right {
          display: none;
          top: 50%;
          transform: translateY(-50%);
          font-size: 20px;
          padding: 14px 18px;
        }
        .left { left: 0; border-radius: 0 14px 14px 0; padding-left: 24px; }
        .right { right: 0; border-radius: 14px 0 0 14px; padding-right: 24px; }

        :host([data-level="2"]) .frame,
        :host([data-level="3"]) .frame { border-width: 14px; }
        :host([data-level="2"]) .top,
        :host([data-level="3"]) .top {
          font-size: 22px;
          padding: 12px 30px 14px;
          border-radius: 0 0 16px 16px;
        }
        :host([data-level="2"]) .left, :host([data-level="2"]) .right,
        :host([data-level="3"]) .left, :host([data-level="3"]) .right { display: block; }
        :host([data-level="3"]) .tint { display: block; }

        .sound {
          display: none;
          top: 0;
          left: 0;
          background: #f9ab00;
          color: #202124;
          padding: 6px 14px 8px;
          border-radius: 0 0 10px 0;
          letter-spacing: 0.1em;
        }
        :host([data-level="2"]) .sound,
        :host([data-level="3"]) .sound { font-size: 18px; padding: 10px 22px 12px; border-radius: 0 0 14px 0; }
        .sound-frame {
          display: none;
          position: absolute;
          inset: 0;
          box-sizing: border-box;
          border: 8px solid #f9ab00;
          border-radius: 4px;
        }
        :host([data-level="2"]) .sound-frame,
        :host([data-level="3"]) .sound-frame { border-width: 14px; }
        :host([data-mic="on"]) .sound-frame { inset: 8px; }
        :host([data-mic="on"][data-level="2"]) .sound-frame,
        :host([data-mic="on"][data-level="3"]) .sound-frame { inset: 14px; }
        :host([data-sound="on"]) .sound,
        :host([data-sound="on"]) .sound-frame { display: block; }
        :host([data-mic="off"]) .tint,
        :host([data-mic="off"]) .frame,
        :host([data-mic="off"]) .mic { display: none; }
      </style>
      <div class="tint"></div>
      <div class="frame"></div>
      <div class="sound-frame"></div>
      <div class="flag mic top">MUTED</div>
      <div class="flag mic left">MUTED</div>
      <div class="flag mic right">MUTED</div>
      <div class="flag sound">SOUND OFF</div>
    `;
  }

  // In fullscreen the browser paints only the fullscreen element's subtree,
  // so the overlay has to live inside it.
  function mountPoint() {
    return document.fullscreenElement || document.documentElement;
  }

  function show(muted, sound) {
    if (!host) {
      if (!muted && !sound) return;
      buildOverlay();
    }
    const parent = mountPoint();
    if (host.parentNode !== parent) parent.appendChild(host);
    host.dataset.level = level;
    host.dataset.mic = muted ? 'on' : 'off';
    host.dataset.sound = sound ? 'on' : 'off';
    host.style.display = muted || sound ? 'block' : 'none';
  }

  // ---- Telling background.js about the call --------------------------------

  // Sent when the state changes, and again every few seconds so the badge
  // heals if background.js lost a message or was restarted.
  const HEARTBEAT_MS = 5000;
  let reported = null;
  let reportedAt = 0;

  function report(state, force) {
    const now = Date.now();
    if (!force && state === reported && now - reportedAt < HEARTBEAT_MS) return;
    reported = state;
    reportedAt = now;
    try {
      chrome.runtime.sendMessage({ type: 'call', state }).catch(() => {});
    } catch (error) {
      // The extension was reloaded or removed. The border still works here.
    }
  }

  function render() {
    if (!IN_MEET) {
      show(everyTab && mutedInMeet, everyTab && soundOff);
      return;
    }
    const state = callState();
    markTitle(state);
    show(state === 'muted', soundOff && state !== 'none');
    report(state, false);
  }

  // ---- Level setting ------------------------------------------------------

  function setLevel(value) {
    if (!LEVELS.includes(value)) return;
    level = value;
    render();
  }

  // If storage can't be read, the level stays at Low.
  try {
    chrome.storage.sync.get({ level: '1' }, (saved) => {
      if (!chrome.runtime.lastError && saved) setLevel(saved.level);
    });
    chrome.storage.onChanged.addListener((changes, area) => {
      if (area === 'sync' && changes.level) setLevel(changes.level.newValue);
    });
  } catch (error) {
    // Nothing to do: Low is the default.
  }

  // background.js keeps three values in storage.local.
  //   mutedInMeet  you are muted in a Meet call and live in none
  //   everyTab     "Show it in my other tabs" is on
  //   soundOff     a Meet tab in a call is muted in Chrome
  // If they can't be read, nothing shows.
  let mutedInMeet = false;
  let everyTab = false;
  let soundOff = false;
  try {
    chrome.storage.local.get({ mutedInMeet: false, everyTab: false, soundOff: false }, (saved) => {
      if (chrome.runtime.lastError || !saved) return;
      mutedInMeet = saved.mutedInMeet === true;
      everyTab = saved.everyTab === true;
      soundOff = saved.soundOff === true;
      render();
    });
    chrome.storage.onChanged.addListener((changes, area) => {
      if (area !== 'local') return;
      if (changes.mutedInMeet) mutedInMeet = changes.mutedInMeet.newValue === true;
      if (changes.everyTab) everyTab = changes.everyTab.newValue === true;
      if (changes.soundOff) soundOff = changes.soundOff.newValue === true;
      render();
    });
  } catch (error) {
    // Nothing to do.
  }

  // ---- Watching -----------------------------------------------------------

  // Other tabs only follow storage, plus fullscreen for where to draw.
  if (!IN_MEET) {
    document.addEventListener('fullscreenchange', render);
    render();
    return;
  }

  // Leaving the page (closing the tab, going to another site) ends the call
  // for this tab.
  window.addEventListener('pagehide', () => report('none', true));

  // The observer makes the border follow a mute toggle at once. The poll
  // catches everything else: joining, leaving, and Meet rebuilding its
  // control bar, which drops the old button.
  new MutationObserver(render).observe(document.documentElement, {
    subtree: true,
    attributes: true,
    attributeFilter: ['data-is-muted'],
  });
  document.addEventListener('fullscreenchange', render);
  setInterval(render, POLL_MS);
  render();
})();

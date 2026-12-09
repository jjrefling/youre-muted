// You're Muted: the part that sees every tab.
//
// Two jobs:
//   1. The badge. While you're muted in a Meet call, the toolbar icon carries
//      a red MUTE badge in every tab and window.
//   2. "Show it in my other tabs" (off unless you turn it on in the popup).
//      Chrome asks you first for access to all sites. Once you say yes,
//      content.js runs in your other tabs and draws the same border there.
//
//   3. Sound off. If a Meet tab in a call is muted in Chrome itself (right-click
//      the tab, Mute site), you won't hear anyone. content.js shows an amber
//      SOUND OFF flag. Chrome tells every extension whether a tab is muted, with
//      no extra permission.
//
// The rule from the Mac app holds here too: a live mic in any Meet call means
// no signal anywhere, and so does a call whose mic state is unclear.

const OTHER_TABS = ['https://*/*', 'http://*/*'];
const SCRIPT_ID = 'other-tabs';
const RED = '#ea4335';

// ---- Calls ----------------------------------------------------------------

// Meet tabs report 'none', 'muted', 'live' or 'unknown'. Calls are kept in
// storage.session, so they survive this worker being stopped and restarted.
// Changes go through one queue so two reports can't overwrite each other.
let queue = Promise.resolve();

function update(change) {
  queue = queue.then(change).catch((error) => console.warn("You're Muted:", error));
  return queue;
}

// `quiet` holds, per Meet tab in a call, whether Chrome has that tab muted.
async function setCall(tabId, state, tabMuted) {
  const { calls = {}, quiet = {} } = await chrome.storage.session.get(['calls', 'quiet']);
  const key = String(tabId);
  if (state === 'muted' || state === 'live' || state === 'unknown') {
    calls[key] = state;
    if (typeof tabMuted === 'boolean') quiet[key] = tabMuted;
  } else {
    delete calls[key];
    delete quiet[key];
  }
  await chrome.storage.session.set({ calls, quiet });
  await publish(calls, quiet);
}

async function setTabMuted(tabId, tabMuted) {
  const { calls = {}, quiet = {} } = await chrome.storage.session.get(['calls', 'quiet']);
  const key = String(tabId);
  if (!(key in calls)) return;
  quiet[key] = tabMuted;
  await chrome.storage.session.set({ quiet });
  await publish(calls, quiet);
}

function soundOffInMeet(calls, quiet) {
  return Object.keys(calls).some((key) => quiet[key] === true);
}

function mutedInMeet(calls) {
  const states = Object.values(calls);
  return states.includes('muted') && states.every((s) => s === 'muted');
}

async function publish(calls, quiet) {
  const muted = mutedInMeet(calls);
  const soundOff = soundOffInMeet(calls, quiet || {});
  await chrome.action.setBadgeText({ text: muted ? 'MUTE' : '' });
  await chrome.action.setTitle({ title: muted ? "You're Muted: you're muted in Meet" : "You're Muted" });
  const was = await chrome.storage.local.get(['mutedInMeet', 'soundOff']);
  if (was.mutedInMeet !== muted || was.soundOff !== soundOff) {
    await chrome.storage.local.set({ mutedInMeet: muted, soundOff });
  }
}

chrome.runtime.onMessage.addListener((message, sender) => {
  const tabId = sender.tab && sender.tab.id;
  if (!message || message.type !== 'call' || typeof tabId !== 'number') return;
  // Only Meet's own pages may report a call.
  if (!sender.url || !sender.url.startsWith('https://meet.google.com/')) return;
  const tabMuted = sender.tab.mutedInfo ? sender.tab.mutedInfo.muted === true : undefined;
  update(() => setCall(tabId, message.state, tabMuted));
});

chrome.tabs.onRemoved.addListener((tabId) => update(() => setCall(tabId, 'none')));

// A Meet tab that starts loading a new page has left its call. If it is still
// a Meet page, its content script reports again within a few seconds.
chrome.tabs.onUpdated.addListener((tabId, info) => {
  if (info.mutedInfo) update(() => setTabMuted(tabId, info.mutedInfo.muted === true));
  if (info.status !== 'loading') return;
  update(async () => {
    const { calls = {} } = await chrome.storage.session.get('calls');
    if (String(tabId) in calls) await setCall(tabId, 'none');
  });
});

// ---- Other tabs -----------------------------------------------------------

async function syncOtherTabs() {
  const on = await chrome.permissions.contains({ origins: OTHER_TABS });
  const registered = await chrome.scripting.getRegisteredContentScripts({ ids: [SCRIPT_ID] });
  if (on && registered.length === 0) {
    await chrome.scripting.registerContentScripts([{
      id: SCRIPT_ID,
      matches: OTHER_TABS,
      excludeMatches: ['https://meet.google.com/*'],
      js: ['content.js'],
      runAt: 'document_idle',
      persistAcrossSessions: true,
    }]);
    // Tabs that are already open get the script now. content.js stops itself
    // if a tab has it already. Pages Chrome protects (the Web Store, chrome://)
    // refuse, and that's fine.
    const tabs = await chrome.tabs.query({});
    await Promise.all(tabs.map((tab) => {
      if (!tab.url || !/^https?:/.test(tab.url) || tab.url.startsWith('https://meet.google.com/')) return null;
      return chrome.scripting.executeScript({ target: { tabId: tab.id }, files: ['content.js'] }).catch(() => {});
    }));
  } else if (!on && registered.length > 0) {
    await chrome.scripting.unregisterContentScripts({ ids: [SCRIPT_ID] });
  }
  // Tabs that already have the script hide the border when this turns false.
  await chrome.storage.local.set({ everyTab: on });
}

chrome.permissions.onAdded.addListener(() => update(syncOtherTabs));
chrome.permissions.onRemoved.addListener(() => update(syncOtherTabs));

// ---- Start ----------------------------------------------------------------

async function start() {
  await chrome.action.setBadgeBackgroundColor({ color: RED });
  if (chrome.action.setBadgeTextColor) await chrome.action.setBadgeTextColor({ color: '#ffffff' });
  await syncOtherTabs();
  const { calls = {}, quiet = {} } = await chrome.storage.session.get(['calls', 'quiet']);
  await publish(calls, quiet);
}

chrome.runtime.onInstalled.addListener(() => update(start));
chrome.runtime.onStartup.addListener(() => update(start));

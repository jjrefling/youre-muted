// The picker saves one value, "level" ('1', '2' or '3'). content.js listens
// for the change and restyles the overlay in any open Meet tab.

const form = document.getElementById('levels');

chrome.storage.sync.get({ level: '1' }, (saved) => {
  const value = saved && saved.level;
  const input = form.querySelector(`input[value="${value}"]`) || form.querySelector('input[value="1"]');
  input.checked = true;
});

form.addEventListener('change', (event) => {
  if (event.target.name === 'level') chrome.storage.sync.set({ level: event.target.value });
});

// "Show the border in my other tabs too" is the optional permission itself:
// on means Chrome has granted access to all sites. background.js hears the
// grant or the removal and turns the border in other tabs on or off.
const OTHER_TABS = { origins: ['https://*/*', 'http://*/*'] };
const everyTab = document.getElementById('every-tab');

chrome.permissions.contains(OTHER_TABS, (on) => { everyTab.checked = on === true; });

everyTab.addEventListener('change', () => {
  if (everyTab.checked) {
    // Chrome's own prompt opens here. If you say no, the box clears.
    chrome.permissions.request(OTHER_TABS, (granted) => {
      everyTab.checked = !chrome.runtime.lastError && granted === true;
    });
  } else {
    chrome.permissions.remove(OTHER_TABS, () => {
      chrome.permissions.contains(OTHER_TABS, (on) => { everyTab.checked = on === true; });
    });
  }
});

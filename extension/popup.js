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

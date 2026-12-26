// Picks the frame that holds the video being watched, then lets content.js switch it.

function compareRanks(a, b) {
  const i = a.findIndex((value, index) => value !== b[index]);
  return i === -1 ? 0 : b[i] - a[i];
}

async function togglePip(tabId) {
  // Covers tabs opened before the extension was enabled, and sites where Safari only
  // grants access on click. content.js ignores a second injection.
  await browser.scripting.executeScript({ target: { tabId, allFrames: true }, files: ["content.js"] });

  const frames = await browser.scripting.executeScript({
    target: { tabId, allFrames: true },
    func: () => globalThis.pipToggle?.inspect(),
  });
  const [best] = frames
    .filter((frame) => Array.isArray(frame.result))
    .sort((a, b) => compareRanks(a.result, b.result));
  if (!best) return false;

  await browser.scripting.executeScript({
    target: { tabId, frameIds: [best.frameId] },
    func: () => { globalThis.pipToggle.toggle(); },
  });
  return true;
}

async function flashBadge(tabId, text) {
  await browser.action.setBadgeText({ tabId, text });
  setTimeout(() => browser.action.setBadgeText({ tabId, text: "" }), 2000);
}

async function handleToggle(tab) {
  try {
    if (!(await togglePip(tab.id))) await flashBadge(tab.id, "–"); // no video here
  } catch (error) {
    // Safari's own pages, such as the Start Page, do not allow scripts.
    console.error("PiP Toggle:", error);
    await flashBadge(tab.id, "!");
  }
}

browser.action.onClicked.addListener(handleToggle);
browser.runtime.onMessage.addListener((message, sender) => {
  if (message === "toggle" && sender.tab) handleToggle(sender.tab);
});

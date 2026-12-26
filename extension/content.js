// Runs in every frame. Finds the video being watched and switches it in or out of
// Picture in Picture.
//
// WebKit silently ignores a request to start PiP unless it comes from a user gesture
// inside the page, or the video was already played by one. A toolbar click is not a
// gesture inside the page, hence unlockPlayingVideos() and showPrompt().
(() => {
  if (globalThis.pipToggle) return; // already injected

  const PIP = "picture-in-picture";
  const PROMPT_MS = 6000;

  const isInPip = (video) => video.webkitPresentationMode === PIP;
  const isPlaying = (video) => !video.paused && !video.ended;

  function collectVideos(root, found = []) {
    found.push(...root.querySelectorAll("video"));
    for (const element of root.querySelectorAll("*")) {
      if (element.shadowRoot) collectVideos(element.shadowRoot, found);
    }
    return found;
  }

  // Most significant first: already in PiP, playing, audible, largest on screen.
  function rank(video) {
    const box = video.getBoundingClientRect();
    return [
      isInPip(video) ? 1 : 0,
      isPlaying(video) ? 1 : 0,
      !video.muted && video.volume > 0 ? 1 : 0,
      Math.round(box.width * box.height),
    ];
  }

  function compareRanks(a, b) {
    const i = a.findIndex((value, index) => value !== b[index]);
    return i === -1 ? 0 : b[i] - a[i];
  }

  // Players such as Prime Video keep empty <video> placeholders in the page.
  // Those have no picture, so their videoWidth is 0.
  function findBest() {
    return collectVideos(document)
      .filter((video) => video.videoWidth > 0)
      .map((video) => ({ video, rank: rank(video) }))
      .sort((a, b) => compareRanks(a.rank, b.rank))[0];
  }

  function switchMode(video) {
    video.webkitSetPresentationMode(isInPip(video) ? "inline" : PIP);
  }

  function modeChanges(video, timeout) {
    return new Promise((resolve) => {
      const done = (changed) => {
        clearTimeout(timer);
        video.removeEventListener("webkitpresentationmodechanged", onChange);
        resolve(changed);
      };
      const onChange = () => done(true);
      const timer = setTimeout(() => done(false), timeout);
      video.addEventListener("webkitpresentationmodechanged", onChange);
    });
  }

  let closePrompt = () => {};

  // A button over the video. Clicking it is a gesture inside the page.
  function showPrompt(video) {
    closePrompt();
    const box = video.getBoundingClientRect();
    const host = document.createElement("div");
    host.setAttribute("data-pip-toggle-prompt", "");
    host.popover = "manual"; // top layer: above the player, even in full screen
    host.style.cssText = `all: initial; position: fixed; inset: auto; margin: 0; padding: 0; border: 0;
      background: none; overflow: visible; transform: translate(-50%, -50%);
      left: ${box.left + box.width / 2}px; top: ${box.top + box.height / 2}px;`;

    const button = document.createElement("button");
    button.textContent = "Click to start Picture in Picture";
    button.style.cssText = `font: 600 15px -apple-system, sans-serif; color: #fff; white-space: nowrap;
      background: rgba(20, 20, 22, .88); border: 1px solid rgba(255, 255, 255, .25);
      border-radius: 999px; padding: 12px 20px; cursor: pointer;`;
    button.addEventListener("click", (event) => {
      event.stopPropagation();
      closePrompt();
      video.webkitSetPresentationMode(PIP);
    });
    host.attachShadow({ mode: "closed" }).append(button);

    const timer = setTimeout(() => closePrompt(), PROMPT_MS);
    const onChange = () => closePrompt();
    video.addEventListener("webkitpresentationmodechanged", onChange);
    closePrompt = () => {
      clearTimeout(timer);
      video.removeEventListener("webkitpresentationmodechanged", onChange);
      host.remove();
      closePrompt = () => {};
    };
    document.documentElement.append(host);
    host.showPopover();
  }

  // Called by background.js for a toolbar click.
  globalThis.pipToggle = {
    inspect: () => findBest()?.rank ?? null,
    async toggle() {
      const best = findBest();
      if (!best) return;
      const changed = modeChanges(best.video, 600);
      switchMode(best.video);
      if (!(await changed) && !isInPip(best.video)) showPrompt(best.video);
    },
  };

  // Calling play() on a video that is already playing changes nothing for the viewer,
  // but during a gesture it makes WebKit accept later PiP requests for that video.
  const unlocked = new WeakSet();
  function unlockPlayingVideos(event) {
    if (!event.isTrusted) return;
    for (const video of document.getElementsByTagName("video")) {
      if (unlocked.has(video) || !isPlaying(video)) continue;
      unlocked.add(video);
      video.play().catch(() => {});
    }
  }

  function isTyping(event) {
    const target = event.composedPath()[0];
    return target?.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(target?.tagName ?? "");
  }

  function onKeyDown(event) {
    const isShortcut = event.code === "KeyP" && event.altKey && !event.metaKey && !event.ctrlKey && !event.shiftKey;
    if (!event.isTrusted || !isShortcut || event.repeat || isTyping(event)) return;
    event.preventDefault();
    event.stopImmediatePropagation();
    const best = findBest();
    if (best) switchMode(best.video);
    else browser.runtime.sendMessage("toggle"); // the video may be in another frame
  }

  addEventListener("keydown", onKeyDown, true);
  addEventListener("mousedown", unlockPlayingVideos, true);
  addEventListener("click", unlockPlayingVideos, true);
})();

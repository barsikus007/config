// ==UserScript==
// @name         YouTube Fix
// @namespace    https://github.com/barsikus007/
// @version      3.0.0
// @author       barsikus007
// @description  keep playback active, open Shorts in the regular player, focus on hover, confirm playback prompts, clean share links, sort notifications and add videos to Watch Later from the bell
// @icon         https://www.google.com/s2/favicons?sz=64&domain=youtube.com
// @downloadURL  https://raw.githubusercontent.com/barsikus007/config/master/browser/userscripts/YouTubeFix.user.js
// @match        *://*.youtube.com/*
// @run-at       document-start
// @grant        none
// ==/UserScript==

'use strict';

//? Fuim 0.3: https://greasyfork.org/en/scripts/439993-youtube-shorts-redirect/code
const redirectShorts = () => {
  const id = location.pathname.match(/^\/shorts\/([\w-]{11})\/?$/)?.[1];
  if (!id) return false;
  const params = new URLSearchParams(location.search);
  params.delete('v');
  location.replace(`/watch?v=${id}${params.size ? `&${params}` : ''}${location.hash}`);
  return true;
};

//? q1k 3.1.1: https://greasyfork.org/en/scripts/390352-youtube-stay-active-and-play-forever/code
const stayActive = () => {
  Object.defineProperties(document, {
    webkitHidden: { value: false },
    visibilityState: { value: 'visible' },
    webkitVisibilityState: { value: 'visible' },
  });
  setInterval(() => {
    document.dispatchEvent(new KeyboardEvent('keyup', { bubbles: true, cancelable: true, keyCode: 143, which: 143 }));
  }, 60000);
};

//! Credits: https://boosty.to/xpuct
const initPlayer = () => {
  //? previews also use video.video-stream, bind only once
  const player = document.querySelector('video.video-stream');
  if (!player) return;
  player.onmouseenter = () => {
    player.focus();
    scrollTo({ top: 0, behavior: 'smooth' });
    console.log('YouTube Fix:', 'Player focused and scrolled to');
  };
};

//? YTShareAntiTrack 1.2.1: https://github.com/Xenorio/YTShareAntiTrack/blob/main/YTShareAntiTrack.user.js
const cleanShareLinks = () => {
  for (const input of document.querySelectorAll('input#share-url, input.unified-share-url-input')) {
    const url = URL.parse(input.value);
    if (!url || (!url.searchParams.has('si') && !url.searchParams.has('is'))) continue;
    if (!['youtu.be', 'youtube.com', 'www.youtube.com', 'music.youtube.com', 'm.youtube.com'].includes(url.hostname)) continue;
    url.searchParams.delete('si');
    url.searchParams.delete('is');
    input.value = url.href;
  }
};

//? copy can run before the next tick when YouTube updates the start time
const onShareClick = (event) => {
  if (event.target.closest('#copy-button, yt-copy-link-renderer, ytm-unified-share-panel-renderer')) cleanShareLinks();
};

const selectors = {
  //? https://music.youtube.com/watch?v=q_mvEsO_yiM
  //? https://music.youtube.com/watch?v=eBo3LU7Do9o
  'div#info.style-scope.yt-player-error-message-renderer': {
    popupTexts: [
      'The following content may contain suicide or self-harm topics.',
      // TODO: ru
    ],
    // 'I understand and wish to proceed',
    confirmSelector: '#button button[aria-label="I understand and wish to proceed"]',
  },
};

const checkPopups = () => {
  cleanShareLinks();
  /** @type HTMLCollectionOf<Element> **/
  let popups;
  /** @type selectors[keyof selectors] **/
  let selector;
  const popupTextSelector = Object.keys(selectors).find((popupTextSelector) => document.querySelectorAll(popupTextSelector).length);
  if (!popupTextSelector) return;
  popups = document.querySelectorAll(popupTextSelector);
  selector = selectors[popupTextSelector];
  [...popups].forEach((popup) => {
    const { popupTexts, confirmSelector } = selector;
    if (popup.offsetParent === null) return 'Not visible';
    if (!popupTexts.some((popupText) => popup.innerText.includes(popupText))) return 'Not target';
    popup.querySelector(confirmSelector)?.click();
    // popupNode.remove();
    console.log('YouTube Fix:', 'Confirmed in', popup.innerText);
  });
};

const initNotifications = () => {
  //? Snopy 1.0.0: https://greasyfork.org/en/scripts/608499-youtube-notifications-no-important-section-newest-first/code
  const units = [
    [/^(second|сек)/, 1],
    [/^(minute|мин)/, 60],
    [/^(hour|ч)/, 3600],
    [/^(day|д)/, 86400],
    [/^(week|нед)/, 604800],
    [/^(month|мес)/, 2592000],
    [/^(year|год|лет)/, 31536000],
  ];
  const age = (row) => {
    const meta = row.querySelector('.metadata');
    const time = row.data?.sentTimeText?.simpleText ?? meta?.querySelector('yt-formatted-string:last-of-type')?.textContent ?? meta?.textContent;
    const text = time?.trim().toLowerCase() ?? '';
    if (/^(just now|now|только что|сейчас)$/.test(text)) return 0;
    const match = text.match(/^(?:(\d+|an?|one)\s+)?(\S+)\s+(?:ago|назад)$/);
    if (!match) return Infinity;
    const unit = units.find(([pattern]) => pattern.test(match[2]));
    return unit ? (Number(match[1]) || 1) * unit[1] : Infinity;
  };

  //? https://github.com/dnwjn/youtube-watch-later/blob/main/src/helpers/api.ts
  const addToWatchLater = async (videoId) => {
    const config = window.ytcfg;
    const clientVersion = config?.get('INNERTUBE_CLIENT_VERSION') || config?.get('INNERTUBE_CONTEXT_CLIENT_VERSION') || config?.get('INNERTUBE_CONTEXT')?.client?.clientVersion;
    if (!clientVersion) throw new Error('missing YouTube client version');

    const cookies = document.cookie;
    const cookie = (name) => cookies.match(new RegExp(`(?:^|;\\s*)${name}=([^;]+)`))?.[1];
    const thirdParty = cookie('__Secure-3PAPISID');
    const timestamp = Math.floor(Date.now() / 1000);
    const auth = [];
    for (const [scheme, value] of [
      ['SAPISIDHASH', cookie('SAPISID') || thirdParty],
      ['SAPISID1PHASH', cookie('__Secure-1PAPISID')],
      ['SAPISID3PHASH', thirdParty],
    ]) {
      if (!value) continue;
      const input = new TextEncoder().encode(`${timestamp} ${value} ${location.origin}`);
      const hash = await crypto.subtle.digest('SHA-1', input);
      const hex = Array.from(new Uint8Array(hash), (byte) => byte.toString(16).padStart(2, '0')).join('');
      auth.push(`${scheme} ${timestamp}_${hex}`);
    }
    if (!auth.length) throw new Error('missing YouTube session');

    const headers = {
      'Content-Type': 'application/json',
      Authorization: auth.join(' '),
      'X-Youtube-Client-Name': '1',
      'X-Youtube-Client-Version': clientVersion,
      'X-Goog-AuthUser': String(config.get('SESSION_INDEX') ?? 0),
    };
    const visitor = config.get('VISITOR_DATA');
    if (visitor) headers['X-Goog-Visitor-Id'] = visitor;
    const pageId = config.get('DELEGATED_SESSION_ID');
    if (pageId) headers['X-Goog-PageId'] = pageId;
    const response = await fetch('/youtubei/v1/browse/edit_playlist', {
      method: 'POST',
      mode: 'same-origin',
      redirect: 'error',
      headers,
      body: JSON.stringify({
        context: { client: { clientName: 'WEB', clientVersion } },
        playlistId: 'WL',
        actions: [{ action: 'ACTION_ADD_VIDEO', addedVideoId: videoId }],
      }),
    });
    if (!response.ok || (await response.json()).status !== 'STATUS_SUCCEEDED') throw new Error('Watch Later request failed');
  };

  //? BunCat09 2.0.0: https://greasyfork.org/en/scripts/588234-youtube-watch-later-button/code
  const videoIdOf = (row) => {
    for (const link of row.querySelectorAll('a[href]')) {
      if (link.origin !== location.origin) continue;
      const id = link.pathname === '/watch' ? new URLSearchParams(link.search).get('v') : link.pathname.match(/^\/(?:shorts|live)\/([^/]+)/)?.[1];
      if (/^[\w-]{11}$/.test(id)) return id;
    }
  };

  const states = new Map();
  const labels = {
    idle: ['◷', 'add to Watch Later'],
    pending: ['⋯', 'adding to Watch Later'],
    saved: ['✓', 'added to Watch Later'],
    failed: ['!', 'failed to add to Watch Later, click to retry'],
  };
  const updateButton = (row) => {
    const id = videoIdOf(row);
    let button = row.querySelector('.ytf-watch-later');
    if (!id) return button?.remove();
    if (!button) {
      button = document.createElement('button');
      button.type = 'button';
      button.className = 'ytf-watch-later';
      button.onclick = async (event) => {
        event.preventDefault();
        event.stopPropagation();
        //? YouTube reuses notification rows for other videos
        const videoId = videoIdOf(row);
        if (!videoId || button.disabled) return;
        states.set(videoId, 'pending');
        refresh();
        try {
          await addToWatchLater(videoId);
          states.set(videoId, 'saved');
        } catch (error) {
          states.set(videoId, 'failed');
          console.error('YouTube Fix:', error);
        }
        refresh();
      };
      row.append(button);
    }
    const state = states.get(id) ?? 'idle';
    if (button.dataset.state === state) return;
    button.dataset.state = state;
    button.disabled = state === 'pending' || state === 'saved';
    [button.textContent, button.title] = labels[state];
    button.setAttribute('aria-label', button.title);
  };

  const style = document.createElement('style');
  style.textContent = `
    ytd-popup-container #sections:has(ytd-notification-renderer) yt-multi-page-menu-section-renderer { border: none !important }
    ytd-popup-container #sections:has(ytd-notification-renderer) #section-title { display: none !important }
    ytd-notification-renderer:has(> .ytf-watch-later) { position: relative }
    .ytf-watch-later {
      position: absolute; right: 8px; bottom: 6px; width: 32px; height: 32px; z-index: 1;
      border: none; border-radius: 50%; background: transparent; color: var(--yt-spec-text-primary);
      font: 22px/1 sans-serif; cursor: pointer;
    }
    .ytf-watch-later:enabled:hover { background: var(--yt-spec-badge-chip-background) }
    .ytf-watch-later:disabled { cursor: default }
    .ytf-watch-later[data-state="saved"] { color: var(--yt-spec-call-to-action) }
    .ytf-watch-later[data-state="failed"] { color: var(--yt-spec-error-indicator, red) }
  `;
  document.head.append(style);

  let panel;
  const refresh = () => {
    if (!panel?.isConnected) return;
    const rows = [...panel.querySelectorAll('#sections yt-multi-page-menu-section-renderer #items > ytd-notification-renderer')];
    if (!rows.length) return;
    rows.forEach(updateButton);
    //? keep the last list and its pagination marker, move only out-of-order rows
    const list = rows.at(-1).parentElement;
    let next = list.querySelector('ytd-notification-renderer');
    const sorted = rows.map((row) => ({ row, age: age(row) })).sort((a, b) => a.age - b.age);
    for (const { row } of sorted) {
      if (row === next) next = next.nextElementSibling;
      else list.insertBefore(row, next);
    }
    observer.takeRecords();
  };

  let timer;
  const observer = new MutationObserver(() => {
    clearTimeout(timer);
    timer = setTimeout(refresh, 100);
  });
  document.addEventListener(
    'click',
    (event) => {
      if (!event.target.closest('ytd-notification-topbar-button-renderer')) return;
      clearTimeout(timer);
      observer.disconnect();
      let tries = 40;
      const findPanel = () => {
        panel = document.querySelector('ytd-popup-container ytd-multi-page-menu-renderer:has(#sections ytd-notification-renderer)');
        if (!panel) {
          if (--tries) timer = setTimeout(findPanel, 150);
          return;
        }
        refresh();
        observer.observe(panel, { childList: true, subtree: true, attributeFilter: ['href'] });
      };
      timer = setTimeout(findPanel, 100);
    },
    true,
  );
};

const initUI = () => {
  initPlayer();
  document.addEventListener('click', onShareClick, true);
  setInterval(checkPopups, 250);
  if (location.origin === 'https://www.youtube.com' && window === window.top) initNotifications();
};

if (!redirectShorts()) {
  window.addEventListener('yt-navigate-finish', redirectShorts, true);
  stayActive();
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', initUI, { once: true });
  else initUI();
}

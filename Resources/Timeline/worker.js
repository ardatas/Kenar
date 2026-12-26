'use strict';

const host = 'dev.egemenbaha.kenar_timeline';
const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const peers = new Set();
const results = new Set(['ok', 'paused', 'unavailable', 'changed', 'live']);
let selected = null, native = null, retry = null, backoff = 1000, revision = 0;
let outsideChrome = false;
let queue = Promise.resolve();

function send(port, message) {
    try { port.postMessage(message); } catch { /* Disconnected. */ }
}

function state() {
    if (native) send(native, {type: 'state', target: selected?.target || ''});
}

function badge(tabId, ready) {
    chrome.action.setBadgeText({tabId, text: ready ? '▶' : ''}).catch(() => {});
    const title = ready ? 'Kenar Timeline · Swipe along the edge to seek 1, 5 or 10 seconds · Hold a corner for 2× speed'
                        : 'Kenar Timeline · Click to enable on this page';
    chrome.action.setTitle({tabId, title}).catch(() => {});
}

function choose(peer) {
    if ((!selected && !peer) || (selected?.peer === peer && selected?.video === peer?.video)) return;
    if (selected) {
        send(selected.peer.port, {type: 'cancel'});
        badge(selected.peer.tabId, false);
    }
    // A new route also invalidates commands queued before switching away
    // and back to the same tab, even when its video element never changed.
    selected = peer ? {peer, video: peer.video, target: crypto.randomUUID()} : null;
    if (peer) badge(peer.tabId, true);
    state();
}

async function focusedVideo() {
    if (outsideChrome) return null;
    const win = await chrome.windows.getLastFocused({populate: true});
    const tab = !outsideChrome && win?.focused && win.tabs?.find(t => t.active);
    if (!tab) return null;
    const videos = [...peers].filter(p => p.tabId === tab.id && p.video);
    const playing = videos.filter(p => p.playing);
    const choices = playing.length ? playing : videos;
    return choices.length === 1 ? choices[0] : null;
}

function validCommand(m) {
    return typeof m?.id === 'string' && uuid.test(m.id) &&
        typeof m.target === 'string' && uuid.test(m.target) &&
        (m.type === 'seek' ? Number.isInteger(m.seconds) && m.seconds !== 0 && Math.abs(m.seconds) <= 120
                           : ['boost', 'pulse', 'restore'].includes(m.type) && m.seconds === 0);
}

async function dispatch(source, message, route) {
    if (source !== native) return;
    let active;
    try { active = await focusedVideo(); } catch { active = null; }
    if (source !== native) return;
    if (!route || route !== selected || route.peer !== active ||
        route.target !== message.target || route.video !== active.video) {
        send(source, {type: 'feedback', id: message.id, result: 'changed'});
        if (route && selected === route && route.peer !== active) refresh(true);
        return;
    }
    send(active.port, {type: message.type, target: route.video, id: message.id, seconds: message.seconds});
}

function connect() {
    if (native || retry || ![...peers].some(p => p.video)) return;
    let port;
    try { port = chrome.runtime.connectNative(host); } catch { reconnect(); return; }
    native = port;
    port.onMessage.addListener(message => {
        if (native !== port) return;
        backoff = 1000;
        if (message?.type === 'sync') { state(); return; }
        if (!validCommand(message)) return;
        const route = selected;
        // Never allow asynchronous tab checks to reorder a hold and its release.
        queue = queue.then(() => dispatch(port, message, route)).catch(() => {});
    });
    port.onDisconnect.addListener(() => {
        void chrome.runtime.lastError;
        if (native !== port) return;
        native = null;
        if (selected) {
            send(selected.peer.port, {type: 'cancel'});
            selected = {...selected, target: crypto.randomUUID()};
        }
        reconnect();
    });
    state();
}

function reconnect() {
    if (retry || ![...peers].some(p => p.video)) return;
    retry = setTimeout(() => { retry = null; connect(); }, backoff);
    backoff = Math.min(30000, backoff * 2);
}

function refresh(reset = false) {
    const ticket = ++revision;
    if (reset || (selected && (!peers.has(selected.peer) || selected.video !== selected.peer.video))) {
        choose(null);
    }
    if (![...peers].some(p => p.video)) {
        clearTimeout(retry);
        retry = null;
        backoff = 1000;
        const old = native;
        native = null;
        old?.disconnect();
        return;
    }
    // Keep an idle connection with an empty target while Kenar has focus.
    connect();
    focusedVideo().catch(() => null).then(peer => {
        if (revision === ticket) choose(peer);
    });
}

chrome.runtime.onConnect.addListener(port => {
    const {tab, id} = port.sender || {};
    if (port.name !== 'kenar-video' || id !== chrome.runtime.id || !Number.isInteger(tab?.id)) {
        port.disconnect();
        return;
    }
    // Each port is bound to the exact document/frame that opened it.
    const peer = {port, tabId: tab.id, video: null, playing: false};
    peers.add(peer);
    port.onMessage.addListener(m => {
        if (!peers.has(peer)) return;
        if (m?.type === 'video' && typeof m.target === 'string' && uuid.test(m.target)) {
            peer.video = m.target;
            peer.playing = m.playing === true;
            refresh();
        } else if (m?.type === 'feedback' && selected?.peer === peer && native &&
                   typeof m.id === 'string' && uuid.test(m.id) && results.has(m.result)) {
            send(native, {type: 'feedback', id: m.id, result: m.result});
        }
    });
    port.onDisconnect.addListener(() => {
        void chrome.runtime.lastError;
        peers.delete(peer);
        refresh();
    });
});

chrome.windows.onFocusChanged.addListener(id => {
    // macOS may still report the last browser window during a focus transition.
    outsideChrome = id === chrome.windows.WINDOW_ID_NONE;
    refresh(true);
});
chrome.tabs.onActivated.addListener(() => refresh(true));
chrome.tabs.onRemoved.addListener(tabId => {
    for (const p of peers) if (p.tabId === tabId) peers.delete(p);
    refresh();
});
chrome.action.onClicked.addListener(async tab => {
    if (!Number.isInteger(tab.id)) return;
    try {
        await chrome.scripting.executeScript({target: {tabId: tab.id, allFrames: true}, files: ['video.js']});
    } catch {
        // A cross-origin subframe can be outside an activeTab grant.
        try {
            await chrome.scripting.executeScript({target: {tabId: tab.id}, files: ['video.js']});
        } catch { /* Internal pages and other restricted contexts. */ }
    }
});

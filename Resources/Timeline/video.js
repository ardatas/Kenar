// Runs in Chrome's isolated content-script world, once per document.
(() => {
    'use strict';
    if (globalThis.__kenarTimelineScan) { globalThis.__kenarTimelineScan(); return; }

    let port = null, selected = null, hold = null, hidden = false, retry = null;
    const observed = new Map();
    const intersection = new IntersectionObserver(entries => {
        for (const e of entries) {
            if (observed.has(e.target)) observed.set(e.target, e.isIntersecting && e.intersectionRatio > 0);
        }
        scan();
    });

    function identity(v) {
        // Keep the source in this isolated world. A site may recycle its
        // video element and MediaSource across in-page navigation.
        const url = new URL(location.href);
        return JSON.stringify([v.currentSrc, url.pathname, url.searchParams.get('v')]);
    }

    function same(item) {
        return item && item.source === identity(item.video) && item.stream === item.video.srcObject;
    }

    function visible(v) {
        if (!observed.get(v) || !v.isConnected || v.readyState < 1 || v.error || v.srcObject) return false;
        if (v.checkVisibility && !v.checkVisibility({opacityProperty: true, visibilityProperty: true})) return false;
        const r = v.getBoundingClientRect();
        return r.width > 0 && r.height > 0 && r.bottom > 0 && r.right > 0 &&
               r.left < innerWidth && r.top < innerHeight && !v.closest('.ad-showing, .ad-interrupting');
    }

    function live(v) {
        return !Number.isFinite(v.duration) || v.duration <= 0 ||
               !!v.closest('.html5-video-player.ytp-live, .html5-video-player.ytp-live-stream');
    }

    function playing(v) { return !v.paused && !v.ended; }

    function candidate() {
        if (hidden || document.visibilityState !== 'visible') return null;
        const visibleVideos = [...observed.keys()].filter(visible);
        const running = visibleVideos.filter(playing);
        const choices = running.length ? running : visibleVideos;
        return choices.length === 1 && !live(choices[0]) ? choices[0] : null;
    }

    function restore() {
        const old = hold;
        if (!old) return;
        hold = null;
        clearTimeout(old.timer);
        // Never undo a manual rate change, or touch a replacement source.
        if (same(old.item) && old.item.video.playbackRate === 2) {
            try { old.item.video.playbackRate = old.prior; } catch { /* Player was destroyed. */ }
        }
    }

    function renew() {
        clearTimeout(hold.timer);
        hold.timer = setTimeout(restore, 750);
    }

    function apply(m) {
        if (m.type === 'restore') {
            if (hold?.id === m.id && hold.item.target === m.target) restore();
            return 'ok';
        }
        const item = selected;
        if (!item || item.target !== m.target) return 'changed';
        const v = item.video;
        if (!same(item) || (window === window.top && !document.hasFocus())) return 'changed';
        if (live(v)) return 'live';
        if (candidate() !== v) return 'changed';
        if (m.type === 'seek') {
            if (!Number.isInteger(m.seconds) || !m.seconds || Math.abs(m.seconds) > 120) return 'unavailable';
            const current = v.currentTime, ranges = v.seekable;
            for (let i = 0; i < ranges.length; i++) {
                const start = ranges.start(i), end = Math.min(v.duration, ranges.end(i));
                if (start <= current && current <= end && end > start) {
                    v.currentTime = Math.max(start, Math.min(end, current + m.seconds));
                    return 'ok';
                }
            }
            return 'unavailable';
        }
        if (!playing(v)) return 'paused';
        if (m.type === 'pulse' || hold) {
            if (!hold || hold.id !== m.id || hold.item !== item || v.playbackRate !== 2) return 'changed';
            renew();
            return 'ok';
        }
        if (m.type !== 'boost' || !Number.isFinite(v.playbackRate) || v.playbackRate <= 0) return 'unavailable';
        const prior = v.playbackRate;
        v.playbackRate = 2;
        if (v.playbackRate !== 2) return 'unavailable';
        hold = {id: m.id, item, prior};
        renew();
        return 'ok';
    }

    function connect() {
        const channel = chrome.runtime.connect({name: 'kenar-video'});
        port = channel;
        channel.onMessage.addListener(m => {
            if (port !== channel) return;
            if (m.type === 'cancel') { restore(); return; }
            let result;
            try { result = apply(m); } catch { result = 'unavailable'; }
            if (result !== 'ok' && hold?.id === m.id) restore();
            if (result !== 'ok' || m.type === 'seek' || m.type === 'boost') {
                try { channel.postMessage({type: 'feedback', id: m.id, result}); } catch { restore(); }
            }
            scan();
        });
        channel.onDisconnect.addListener(() => {
            void chrome.runtime.lastError;
            if (port !== channel) return;
            restore();
            port = selected = null;
            if (candidate()) retry = setTimeout(() => { retry = null; scan(); }, 500);
        });
    }

    function scan() {
        const videos = document.querySelectorAll('video');
        for (const v of observed.keys()) {
            if (!v.isConnected) { intersection.unobserve(v); observed.delete(v); }
        }
        for (const v of videos) {
            if (!observed.has(v)) { observed.set(v, false); intersection.observe(v); }
        }
        const v = candidate();
        if (hold && (hold.item.video !== v || !playing(v) || v.playbackRate !== 2 || !same(hold.item))) restore();
        if (!v) {
            clearTimeout(retry);
            retry = null;
            const old = port;
            port = selected = null;
            old?.disconnect();
            return;
        }
        if (retry) return;
        if (selected?.video !== v || !same(selected)) {
            selected = {video: v, source: identity(v), stream: v.srcObject, target: crypto.randomUUID()};
        }
        if (port && selected.playing === playing(v)) return;
        selected.playing = playing(v);
        try {
            if (!port) connect();
            port.postMessage({type: 'video', target: selected.target, playing: selected.playing});
        } catch { restore(); }
    }

    function mediaChanged(event) {
        if (event.target.tagName !== 'VIDEO') return;
        if (event.target === selected?.video && (event.type === 'emptied' || event.type === 'loadstart')) {
            restore();
            selected = null;
        }
        scan();
    }
    for (const event of ['play', 'playing', 'pause', 'ended', 'ratechange', 'loadedmetadata',
                         'loadstart', 'emptied', 'durationchange', 'error']) {
        document.addEventListener(event, mediaChanged, true);
    }
    document.addEventListener('visibilitychange', scan);
    document.addEventListener('fullscreenchange', scan);
    window.addEventListener('blur', restore);
    window.addEventListener('pagehide', () => { hidden = true; scan(); });
    window.addEventListener('pageshow', () => { hidden = false; scan(); });
    window.addEventListener('popstate', scan);
    document.addEventListener('yt-navigate-finish', scan);
    new MutationObserver(records => {
        if (records.some(r => [...r.addedNodes, ...r.removedNodes].some(n =>
            n.nodeType === 1 && (n.tagName === 'VIDEO' || n.querySelector('video'))))) scan();
    }).observe(document, {subtree: true, childList: true});
    globalThis.__kenarTimelineScan = scan;
    scan();
})();

(function (command) {
    'use strict';
    const probe = command?.type === 'probe';
    const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
    const key = Symbol.for('dev.egemenbaha.Kenar.SafariVideo.v1');
    let state;

    function valid(id) { return typeof id === 'string' && uuid.test(id); }
    function playing(v) { return !v.paused && !v.ended; }
    function live(v) {
        return !Number.isFinite(v.duration) || v.duration <= 0 ||
            !!v.closest('.ytp-live, .ytp-live-stream, .vjs-live, [data-live="true"]');
    }

    function visible(el, clip) {
        if (!el.isConnected || el.closest('[hidden], [aria-hidden="true"]')) return null;
        if (el.checkVisibility && !el.checkVisibility({opacityProperty: true, visibilityProperty: true})) return null;
        const style = el.ownerDocument.defaultView.getComputedStyle(el);
        if (style.visibility !== 'visible' || style.display === 'none' || +style.opacity === 0) return null;
        const r = el.getBoundingClientRect();
        const left = Math.max(clip.left, r.left), right = Math.min(clip.right, r.right);
        const top = Math.max(clip.top, r.top), bottom = Math.min(clip.bottom, r.bottom);
        if (right - left < 240 || bottom - top < 128) return null;
        return {area: (right - left) * (bottom - top), left: left - r.left, right: right - r.left,
                top: top - r.top, bottom: bottom - r.top};
    }

    function candidate() {
        const choices = [];
        function visit(doc, clip, depth) {
            const url = doc.location;
            const youtube = /(^|\.)youtube(-nocookie)?\.com$/i.test(url.hostname);
            if (youtube && !/^\/(watch$|embed\/)/.test(url.pathname)) return;
            const lecture = /(^|[./_-])(lectures?|courses?|recordings?|videos?|watch|player|embed|moodle|panopto|opencast|mediasite|tum\.live)([./_-]|$)/i.test(url.hostname + url.pathname);
            for (const v of doc.querySelectorAll('video')) {
                if (!v.currentSrc || v.srcObject || v.error || v.readyState < 1 || live(v)) continue;
                if (v.closest('.ad-showing, .ad-interrupting, .vjs-ad-playing, [data-ad], #inline-player, ytd-video-preview, ytd-thumbnail, ytd-miniplayer')) continue;
                const box = visible(v, clip);
                if (!box) continue;
                if (youtube) {
                    if (!v.closest('#movie_player, .html5-video-player')) continue;
                } else {
                    const player = v.closest('.video-js, .plyr, .jwplayer, .mejs__container, .paella-player, #PanoptoViewer');
                    const full = doc.fullscreenElement?.contains(v) || box.area >= innerWidth * innerHeight * 0.5;
                    if (v.loop || (!lecture && !full && !player)) continue;
                    if (!v.controls && !player && (!lecture || v.autoplay && v.muted)) continue;
                }
                choices.push({v, area: box.area, playing: playing(v)});
            }
            if (depth >= 4) return;
            for (const frame of doc.querySelectorAll('iframe')) {
                try {
                    const child = frame.contentDocument, box = child && visible(frame, clip);
                    if (box) visit(child, box, depth + 1);
                } catch { /* Inaccessible or navigating frame. */ }
            }
        }
        visit(document, {left: 0, top: 0, right: innerWidth, bottom: innerHeight}, 0);
        choices.sort((a, b) => b.playing - a.playing || b.area - a.area);
        const [best, next] = choices;
        if (next && best.playing === next.playing && best.area < next.area * 1.5) return null;
        return best?.v;
    }

    // Keep source and navigation identity inside the page, including SPA routes
    // that reuse both the same element and the same MediaSource.
    function same(item, v) {
        return item && item.video === v && item.src === v.currentSrc && !v.srcObject &&
            item.page === document.location.href && item.frame === v.ownerDocument.location.href;
    }
    function release() {
        const h = state.hold;
        if (!h) return;
        state.hold = null;
        state.released = h.id;
        clearTimeout(h.timer);
        const v = h.video;
        if (v.playbackRate === 2 && !v.srcObject && (!v.currentSrc || v.currentSrc === h.src)) {
            try { v.playbackRate = h.prior; } catch { /* Detached player. */ }
        }
    }
    function forget() {
        release();
        state.item?.events.abort();
        state.item = null;
    }
    function renew(h) {
        clearTimeout(h.timer);
        h.deadline = performance.now() + 750;
        h.timer = setTimeout(() => { if (state.hold === h) release(); }, 750);
    }
    function select(v) {
        const doc = v.ownerDocument, events = new AbortController(), target = crypto.randomUUID().toLowerCase();
        if (!valid(target)) return 'none';
        const item = {video: v, src: v.currentSrc, page: document.location.href, frame: doc.location.href,
                      target, events};
        state.item = item;
        function listen(node, names, handler) {
            for (const name of names.split(' ')) node.addEventListener(name, handler, {signal: events.signal});
        }
        for (const d of new Set([document, doc])) {
            listen(d.defaultView, 'blur pagehide popstate hashchange', forget);
            listen(d, 'visibilitychange', () => { if (d.visibilityState !== 'visible') forget(); });
            listen(d, 'yt-navigate-start', forget);
        }
        listen(v, 'loadstart emptied error', forget);
        listen(v, 'durationchange loadedmetadata', () => { if (live(v) || !same(item, v)) forget(); });
        listen(v, 'pause ended', release);
        listen(v, 'ratechange', () => { if (v.playbackRate !== 2) release(); });
        return item.target;
    }

    function seek(v, seconds) {
        if (!Number.isInteger(seconds) || !seconds || Math.abs(seconds) > 120) return 'unavailable';
        const current = v.currentTime, ranges = v.seekable;
        for (let i = 0; i < ranges.length; i++) {
            const start = ranges.start(i), end = Math.min(ranges.end(i), v.duration);
            if (start <= current && current <= end && end > start) {
                v.currentTime = Math.max(start, Math.min(end, current + seconds));
                return 'ok';
            }
        }
        return 'unavailable';
    }

    try {
        if (!document[key]) Object.defineProperty(document, key, {value: {item: null, hold: null}});
        state = document[key];
        if (document.visibilityState !== 'visible' || !document.hasFocus()) {
            forget();
            return probe ? 'none' : 'changed';
        }
        const {type, target, id, seconds} = command;
        if (!probe && (!valid(id) || !valid(target) || state.item?.target !== target)) return 'changed';
        if (!probe && type !== 'seek' && seconds !== 0) return 'unavailable';
        if (state.hold && (performance.now() >= state.hold.deadline || state.hold.video.playbackRate !== 2 ||
                           !playing(state.hold.video))) release();
        if (!probe && same(state.item, state.item.video) && live(state.item.video)) {
            forget();
            return 'live';
        }
        const v = candidate();
        if (!v || !same(state.item, v)) {
            forget();
            if (!probe) return 'changed';
            return v ? select(v) : 'none';
        }
        if (probe) {
            const current = state.item.target;
            return valid(current) ? current.toLowerCase() : 'none';
        }
        if (type === 'seek') return seek(v, seconds);
        if (type !== 'boost' && type !== 'pulse' && type !== 'restore') return 'unavailable';
        if (type !== 'restore' && !playing(v)) return 'paused';
        if (state.hold) {
            if (state.hold.id !== id) return 'changed';
            if (type === 'restore') release();
            else renew(state.hold);
            return 'ok';
        }
        if (type !== 'boost' || id === state.released) return 'changed';
        const prior = v.playbackRate;
        if (!Number.isFinite(prior) || prior <= 0) return 'unavailable';
        state.hold = {id, video: v, src: v.currentSrc, prior};
        renew(state.hold);
        v.playbackRate = 2;
        if (v.playbackRate === 2) return 'ok';
        release();
        return 'unavailable';
    } catch {
        try { if (state) forget(); } catch { /* No valid player. */ }
        return probe ? 'none' : 'unavailable';
    }
})

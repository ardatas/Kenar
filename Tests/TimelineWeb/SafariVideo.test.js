'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const {randomUUID} = require('node:crypto');
const source = require('node:fs').readFileSync(require('node:path').join(__dirname, '../../Resources/SafariVideo.js'), 'utf8');
const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/;
const watch = 'https://www.youtube.com/watch?v=first';
const fire = (node, type) => node.dispatchEvent(new Event(type));
const ranges = (...pairs) => ({length: pairs.length, start: i => pairs[i][0], end: i => pairs[i][1]});

function page(url = watch) {
    const window = new EventTarget();
    window.getComputedStyle = node => node.style;
    const nodes = {video: [], iframe: []};
    return Object.assign(new EventTarget(), {
        defaultView: window, location: new URL(url), visibilityState: 'visible', focused: true,
        hasFocus() { return this.focused; },
        querySelectorAll: selector => nodes[selector],
        add(tag, props) {
            const node = Object.assign(new EventTarget(), {
                ownerDocument: this, isConnected: true, selectors: new Set(),
                style: {visibility: 'visible', display: 'block', opacity: '1'},
                rect: {left: 0, top: 0, right: 800, bottom: 450},
                closest(selector) { return selector.split(', ').some(s => this.selectors.has(s)) ? this : null; },
                getBoundingClientRect() { return this.rect; }
            }, props);
            nodes[tag].push(node);
            return node;
        },
        video(props = {}) {
            return this.add('video', {
                currentSrc: 'blob:example', readyState: 4, duration: 300, currentTime: 50,
                seekable: ranges([0, 300]), paused: false, ended: false, playbackRate: 1.25,
                controls: true, selectors: new Set(['#movie_player']),
                play() { throw Error('Must never start playback'); }, ...props
            });
        }
    });
}

function fixture(url) {
    const doc = page(url), win = doc.defaultView, timers = new Map(), id = randomUUID();
    let time = 0, ticket = 0;
    const context = vm.createContext({
        document: doc, window: win, innerWidth: 1280, innerHeight: 800, crypto: {randomUUID},
        AbortController, performance: {now: () => time},
        setTimeout(fn, delay) { timers.set(++ticket, {fn, at: time + delay}); return ticket; },
        clearTimeout(token) { timers.delete(token); }
    });
    function tick(ms, deliver = true) {
        time += ms;
        for (const [token, timer] of timers) {
            if (deliver && timer.at <= time) { timers.delete(token); timer.fn(); }
        }
    }
    // Safari evaluates a fresh expression for every Apple event, in the same page.
    function send(type, target, seconds = 0, request = id) {
        const command = JSON.stringify({type, target, id: request, seconds});
        return vm.runInContext(source + '(' + command + ')', context);
    }
    return {doc, win, send, probe: () => send('probe'), tick};
}

test('probes expose only a stable opaque ID for the same document, element and media', () => {
    const {doc, send, probe} = fixture();
    assert.equal(probe(), 'none');
    const v = doc.video(), target = probe();
    assert.match(target, uuid);
    assert.equal(probe(), target);
    doc.location.search = '?v=second';
    assert.equal(send('seek', target, 10), 'changed');
    const next = probe();
    assert.match(next, uuid);
    assert.notEqual(next, target);
    assert.equal(send('seek', target, 10), 'changed');
    v.currentSrc = 'blob:next';
    assert.equal(send('boost', next), 'changed');
    const changed = probe();
    fire(v, 'loadstart');
    assert.notEqual(probe(), changed);
    assert.equal(v.currentTime, 50);
    assert.equal(v.playbackRate, 1.25);
});

test('hidden pages, generic browsing, previews, ads and streams are ineligible', () => {
    for (const url of ['https://youtube.com/', 'https://youtube.com/results', 'https://example.test/news']) {
        const {doc, probe} = fixture(url);
        doc.video();
        assert.equal(probe(), 'none');
    }
    for (const props of [
        {isConnected: false}, {readyState: 0}, {currentSrc: ''}, {error: {}}, {srcObject: {}},
        {duration: Infinity}, {duration: NaN}, {duration: 0}, {checkVisibility: () => false},
        {rect: {left: 0, top: 900, bottom: 1200, right: 500}},
        {rect: {left: 0, top: 0, right: 120, bottom: 90}},
        ...['.ytp-live', '.ad-interrupting', '.ad-showing', '#inline-player', 'ytd-video-preview']
            .map(s => ({selectors: new Set(['#movie_player', s])}))
    ]) {
        const {doc, probe} = fixture();
        doc.video(props);
        assert.equal(probe(), 'none');
    }
    const {doc, probe} = fixture('https://example.test/lectures/1');
    const v = doc.video({controls: false, autoplay: true, muted: true});
    assert.equal(probe(), 'none');
    v.controls = true;
    doc.focused = false;
    assert.equal(probe(), 'none');
    doc.focused = true;
    doc.visibilityState = 'hidden';
    assert.equal(probe(), 'none');
});

test('only an unambiguous player is targeted, preferring playback and rejecting a switch', () => {
    const {doc, send, probe} = fixture('https://example.test/course/42');
    const a = doc.video({paused: true}), b = doc.video();
    const target = probe();
    assert.equal(send('seek', target, 10), 'ok');
    assert.deepEqual([a.currentTime, b.currentTime], [50, 60]);
    a.paused = false;
    assert.equal(probe(), 'none');
    b.rect = {left: 0, top: 0, right: 300, bottom: 180};
    const next = probe();
    assert.match(next, uuid);
    assert.notEqual(next, target);
    a.isConnected = false;
    assert.equal(send('seek', next, 10), 'changed');
    assert.equal(b.currentTime, 60);
});

test('same-origin lecture frames must be visible and keep their media identity', () => {
    const {doc, probe, send} = fixture('https://school.example/course/physics');
    const child = page('https://school.example/player/1');
    const frame = doc.add('iframe', {contentDocument: child});
    Object.defineProperty(doc.add('iframe'), 'contentDocument', {get() { throw Error('cross-origin'); }});
    const v = child.video({paused: true});
    const target = probe();
    assert.match(target, uuid);
    assert.equal(send('seek', target, -5), 'ok');
    assert.equal(v.currentTime, 45);
    child.location.hash = '#another';
    assert.equal(send('seek', target, 4), 'changed');
    frame.style.opacity = '0';
    assert.equal(probe(), 'none');
});

test('seeks clamp to the current seekable segment and never unpause', () => {
    const {doc, probe, send} = fixture();
    const v = doc.video({paused: true, seekable: ranges([5, 65], [100, 350])});
    const t = probe();
    assert.equal(send('boost', t), 'paused');
    assert.equal(send('seek', t, 80), 'ok');
    assert.equal(v.currentTime, 65);
    assert.equal(send('seek', t, -80), 'ok');
    assert.equal(v.currentTime, 5);
    v.currentTime = 90;
    assert.equal(send('seek', t, 1), 'unavailable');
    v.currentTime = 290;
    assert.equal(send('seek', t, 40), 'ok');
    assert.equal(v.currentTime, 300);
    assert.equal(v.paused, true);
    for (const n of [0, -121, 121, 1.5, '5']) assert.equal(send('seek', t, n), 'unavailable');
    v.seekable = ranges();
    assert.equal(send('seek', t, 1), 'unavailable');
    v.duration = Infinity;
    assert.equal(send('seek', t, 1), 'live');
});

test('boost, heartbeat and restoration are bound to one target and one request', () => {
    const {doc, probe, send, tick} = fixture();
    const v = doc.video(), t = probe(), wrong = randomUUID();
    assert.equal(send('boost', wrong), 'changed');
    assert.equal(send('boost', t, 0, 'not-an-id'), 'changed');
    assert.equal(send('boost', t, 5), 'unavailable');
    assert.equal(send('unknown', t), 'unavailable');
    assert.equal(send('pulse', t), 'changed');
    assert.equal(send('boost', t), 'ok');
    assert.equal(send('boost', t), 'ok');
    assert.equal(v.playbackRate, 2);
    assert.equal(send('restore', t, 0, wrong), 'changed');
    assert.equal(send('pulse', t, 0, wrong), 'changed');
    assert.equal(send('restore', wrong), 'changed');
    assert.equal(v.playbackRate, 2);
    tick(600);
    assert.equal(send('pulse', t), 'ok');
    tick(749);
    assert.equal(v.playbackRate, 2);
    assert.equal(send('restore', t), 'ok');
    assert.equal(v.playbackRate, 1.25);
    assert.equal(send('pulse', t), 'changed');
});

test('watchdog releases on time, even if a stale heartbeat beats a throttled timer', () => {
    for (const deliver of [true, false]) {
        const {doc, probe, send, tick} = fixture();
        const v = doc.video(), t = probe();
        assert.equal(send('boost', t), 'ok');
        tick(750, deliver);
        if (deliver) assert.equal(v.playbackRate, 1.25);
        assert.equal(send('pulse', t), 'changed');
        assert.equal(v.playbackRate, 1.25);
    }
});

test('focus loss, navigation, hidden documents and media events release the exact old speed', () => {
    for (const event of ['blur', 'pagehide', 'popstate', 'hashchange', 'visibilitychange', 'yt-navigate-start',
                          'pause', 'ended', 'emptied', 'error', 'loadstart']) {
        const {doc, win, send, probe} = fixture();
        const v = doc.video({playbackRate: 1.75}), t = probe();
        assert.equal(send('boost', t), 'ok');
        if (event === 'visibilitychange') doc.visibilityState = 'hidden';
        const node = ['blur', 'pagehide', 'popstate', 'hashchange'].includes(event) ? win :
            ['visibilitychange', 'yt-navigate-start'].includes(event) ? doc : v;
        fire(node, event);
        assert.equal(v.playbackRate, 1.75, event);
        assert.equal(send('pulse', t), 'changed');
    }
});

test('manual changes and replacement media are never overwritten', () => {
    const {doc, send, probe, tick} = fixture();
    const v = doc.video(), t = probe();
    assert.equal(send('boost', t), 'ok');
    v.playbackRate = 1.5;
    fire(v, 'ratechange');
    assert.equal(send('restore', t), 'changed');
    assert.equal(send('boost', t), 'changed');
    assert.equal(v.playbackRate, 1.5);
    assert.equal(send('boost', t, 0, randomUUID()), 'ok');
    v.playbackRate = 0.75;
    tick(800);
    assert.equal(v.playbackRate, 0.75);
    const id = randomUUID();
    assert.equal(send('boost', t, 0, id), 'ok');
    v.currentSrc = 'blob:replacement';
    assert.equal(send('restore', t, 0, id), 'changed');
    assert.equal(v.playbackRate, 2);
    assert.notEqual(probe(), t);
});

test('a live transition or a player refusing speed changes leaves no active boost', () => {
    const {doc, send, probe} = fixture();
    const v = doc.video(), t = probe();
    assert.equal(send('boost', t), 'ok');
    v.duration = Infinity;
    fire(v, 'durationchange');
    assert.equal(v.playbackRate, 1.25);
    assert.equal(probe(), 'none');
    v.duration = 90;
    Object.defineProperty(v, 'playbackRate', {get: () => 1.25, set() { throw Error('unsupported'); }});
    const next = probe(), id = randomUUID();
    assert.equal(send('boost', next, 0, id), 'unavailable');
    assert.equal(send('pulse', next, 0, id), 'changed');
});

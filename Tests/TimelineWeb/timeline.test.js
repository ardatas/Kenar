'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const {readFileSync} = require('node:fs');
const {join} = require('node:path');
const {randomUUID} = require('node:crypto');
const source = name => readFileSync(join(__dirname, '../../Resources/Timeline', name), 'utf8');
const tick = () => new Promise(resolve => setImmediate(resolve));

function signal() {
    const listeners = [];
    return {addListener: f => listeners.push(f), fire: (...args) => listeners.forEach(f => f(...args))};
}

function port() {
    return {
        sent: [], onMessage: signal(), onDisconnect: signal(),
        postMessage(m) { assert.ok(!this.closed); this.sent.push(structuredClone(m)); },
        receive(m) { this.onMessage.fire(m); },
        disconnect() { this.closed = true; this.onDisconnect.fire(); }
    };
}

function clock() {
    let time = 0, index = 0;
    const callbacks = new Map();
    return {
        setTimeout(fn, delay) { callbacks.set(++index, {fn, at: time + delay}); return index; },
        clearTimeout(id) { callbacks.delete(id); },
        advance(ms) {
            time += ms;
            for (const [id, item] of callbacks) {
                if (item.at <= time) { callbacks.delete(id); item.fn(); }
            }
        },
        count: () => callbacks.size
    };
}

function player() {
    return {
        tagName: 'VIDEO', currentTime: 30.125, duration: 60, playbackRate: 1.25, paused: false,
        readyState: 4, isConnected: true, currentSrc: 'https://lecture.example/secret.mp4',
        closest() { return this.ad || this.live || false; },
        getBoundingClientRect: () => ({width: 640, height: 360, top: 10, left: 10, right: 650, bottom: 370}),
        seekable: {length: 1, start: () => 2, end: () => 55}
    };
}

function content() {
    const tm = clock(), video = player(), videos = [video], listeners = {}, ports = [];
    let intersect;
    const addEventListener = (name, f) => { (listeners[name] ||= []).push(f); };
    const fire = (type, target = video) => listeners[type]?.forEach(f => f({type, target}));
    const window = {addEventListener};
    window.top = window;
    const document = {
        addEventListener, visibilityState: 'visible', hasFocus: () => true,
        querySelectorAll: selector => selector === 'video' ? videos : []
    };
    const chrome = {runtime: {connect({name}) {
        assert.equal(name, 'kenar-video');
        const p = port(); ports.push(p); return p;
    }}};
    const context = vm.createContext({...tm, chrome, document, window, URL, crypto: {randomUUID},
        location: {href: 'https://lecture.example/watch?v=a'}, innerWidth: 800, innerHeight: 600,
        IntersectionObserver: class {
            constructor(f) { intersect = (target, show = true) => f([{target, isIntersecting: show, intersectionRatio: +show}]); }
            observe() {} unobserve() {}
        },
        MutationObserver: class { observe() {} }
    });
    const inject = () => vm.runInContext(source('video.js'), context);
    inject();
    assert.equal(ports.length, 0);
    intersect(video);
    const p = ports[0], target = p.sent[0].target, id = randomUUID();
    const cmd = (type, fields = {}) => p.receive({type, target, id, seconds: 0, ...fields});
    return {tm, fire, inject, intersect, ports, cmd, video, videos, document, context, p, target};
}

test('one isolated listener per document, fractional seconds preserved and clamped to seekable', () => {
    const {inject, ports, video, cmd, p, fire, target} = content();
    inject();
    assert.equal(ports.length, 1);
    assert.deepEqual(p.sent, [{type: 'video', target, playing: true}]);
    video.paused = true;
    fire('pause');
    assert.equal(p.sent.at(-1).target, target);
    cmd('seek', {seconds: 1});
    assert.equal(video.currentTime, 31.125);
    cmd('seek', {seconds: -1});
    assert.equal(video.currentTime, 30.125);
    cmd('seek', {seconds: 100});
    assert.equal(video.currentTime, 55);
    cmd('seek', {seconds: -100});
    assert.equal(video.currentTime, 2);
    assert.equal(video.paused, true);
    video.seekable.length = 0;
    cmd('seek', {seconds: 5});
    assert.equal(video.currentTime, 2);
    assert.equal(p.sent.at(-1).result, 'unavailable');
    cmd('boost');
    assert.equal(video.playbackRate, 1.25);
    assert.equal(p.sent.at(-1).result, 'paused');
});

test('a pulse never starts a hold, a matching pulse renews it, stale release is harmless', () => {
    const {cmd, video, tm} = content();
    cmd('pulse');
    assert.equal(video.playbackRate, 1.25);
    cmd('boost');
    assert.equal(video.playbackRate, 2);
    tm.advance(720);
    cmd('pulse');
    cmd('restore', {id: randomUUID()});
    tm.advance(749);
    assert.equal(video.playbackRate, 2);
    tm.advance(1);
    assert.equal(video.playbackRate, 1.25);
    cmd('pulse');
    assert.equal(video.playbackRate, 1.25);
    assert.equal(tm.count(), 0);
});

test('hold releases on every exit and respects manual speed changes', () => {
    for (const reason of ['pause', 'hidden', 'blur', 'pagehide', 'disconnect', 'restore', 'cancel', 'manual']) {
        const {cmd, video, fire, document, p} = content();
        cmd('boost');
        if (reason === 'pause') { video.paused = true; fire('pause'); }
        if (reason === 'hidden') { document.visibilityState = 'hidden'; fire('visibilitychange'); }
        if (reason === 'disconnect') p.disconnect();
        if (reason === 'restore' || reason === 'cancel') cmd(reason);
        if (reason === 'blur' || reason === 'pagehide') fire(reason);
        if (reason === 'manual') { video.playbackRate = 1.75; fire('ratechange'); cmd('restore'); }
        assert.equal(video.playbackRate, reason === 'manual' ? 1.75 : 1.25, reason);
    }
});

test('never seek live media, unfocused pages, replacement sources or a different video', () => {
    for (const reason of ['live', 'unfocused', 'source', 'navigation', 'ambiguous', 'invisible', 'ad']) {
        const {cmd, video, context, document, videos, intersect, inject} = content();
        if (reason === 'live') video.duration = Infinity;
        if (reason === 'unfocused') document.hasFocus = () => false;
        if (reason === 'source') video.currentSrc = 'https://lecture.example/second.mp4';
        if (reason === 'navigation') context.location.href = 'https://lecture.example/watch?v=b';
        if (reason === 'ambiguous') { videos.push(player()); inject(); intersect(videos[1]); }
        if (reason === 'invisible') intersect(video, false);
        if (reason === 'ad') video.ad = true;
        cmd('seek', {seconds: 1});
        assert.ok(videos.every(v => v.currentTime === 30.125), reason);
    }
});

function background() {
    const tm = clock(), hosts = [], injected = [], badges = [];
    const win = {focused: true, tabs: [{id: 5, active: true}]};
    const chrome = {
        runtime: {id: 'ext', onConnect: signal(), connectNative(name) {
            assert.equal(name, 'dev.egemenbaha.kenar_timeline');
            const p = port(); hosts.push(p); return p;
        }},
        windows: {WINDOW_ID_NONE: -1, onFocusChanged: signal(), getLastFocused: async () => win},
        tabs: {onActivated: signal(), onRemoved: signal()},
        action: {onClicked: signal(), setBadgeText: async b => badges.push(b), setTitle: async () => {}},
        scripting: {executeScript: async a => injected.push(structuredClone(a))}
    };
    vm.runInNewContext(source('worker.js'), {...tm, chrome, crypto: {randomUUID}});
    const peer = (tabId = 5, playing = true) => {
        const p = port();
        p.name = 'kenar-video';
        p.sender = {id: 'ext', tab: {id: tabId}};
        chrome.runtime.onConnect.fire(p);
        p.target = randomUUID();
        p.receive({type: 'video', target: p.target, playing});
        return p;
    };
    return {tm, hosts, injected, badges, chrome, win, peer};
}

test('worker sends opaque state only, validates packets and rechecks focus at delivery', async () => {
    const {hosts, badges, chrome, win, peer} = background();
    assert.equal(hosts.length, 0);
    const p = peer();
    await tick();
    const host = hosts[0], target = host.sent.at(-1).target, id = randomUUID();
    assert.ok(target && target !== p.target);
    assert.equal(badges.at(-1).text, '▶');
    host.receive({type: 'sync'});
    assert.deepEqual(host.sent.at(-1), {type: 'state', target});
    const message = {type: 'seek', id, target, seconds: -1};
    for (const bad of [{seconds: 121}, {seconds: 0.1}, {id: 'bad'}, {type: 'unknown'}, {target: 'bad'}]) {
        host.receive({...message, ...bad});
    }
    host.receive({...message, url: 'https://private.example/'});
    await tick();
    assert.deepEqual(p.sent, [{...message, target: p.target}]);
    p.receive({type: 'feedback', id, result: 'ok', title: 'secret'});
    assert.deepEqual(host.sent.at(-1), {type: 'feedback', id, result: 'ok'});
    win.focused = false;
    host.receive(message);
    await tick();
    assert.equal(p.sent.at(-1).type, 'cancel');
    assert.deepEqual(host.sent.at(-1), {type: 'state', target: ''});
    assert.ok(!host.closed);
    win.focused = true;
    chrome.windows.onFocusChanged.fire(4);
    await tick();
    assert.notEqual(host.sent.at(-1).target, target);
    host.receive(message);
    await tick();
    assert.equal(p.sent.filter(m => m.type === 'seek').length, 1);
});

test('tab switch, stale queue, frame ambiguity, reconnect and complete cleanup', async () => {
    const {hosts, chrome, peer, tm, win} = background();
    const a = peer(), b = peer(9);
    await tick();
    const host = hosts[0], oldTarget = host.sent.at(-1).target;
    host.receive({type: 'boost', target: oldTarget, id: randomUUID(), seconds: 0});
    win.tabs[0].id = 9;
    chrome.tabs.onActivated.fire({tabId: 9});
    await tick();
    assert.ok(!a.sent.some(m => m.type === 'boost') && !b.sent.length);
    const other = peer(9);
    await tick();
    assert.equal(host.sent.at(-1).target, '');
    other.disconnect();
    await tick();
    const target = host.sent.at(-1).target;
    assert.ok(target && target !== oldTarget);
    const id = randomUUID();
    for (const type of ['boost', 'pulse', 'restore']) host.receive({type, id, target, seconds: 0});
    await tick();
    assert.deepEqual(b.sent.slice(-3).map(m => m.type), ['boost', 'pulse', 'restore']);
    host.disconnect();
    assert.equal(b.sent.at(-1).type, 'cancel');
    tm.advance(1000);
    assert.ok(hosts[1].sent.at(-1).target && hosts[1].sent.at(-1).target !== target);
    a.disconnect();
    b.disconnect();
    assert.ok(hosts[1].closed);
    assert.equal(tm.count(), 0);
});

test('explicit action injects just the clicked tab, idle worker has no native port or timers', async () => {
    const {hosts, injected, chrome, tm} = background();
    chrome.action.onClicked.fire({id: 11});
    await tick();
    assert.deepEqual(injected, [{target: {tabId: 11, allFrames: true}, files: ['video.js']}]);
    assert.equal(hosts.length, 0);
    assert.equal(tm.count(), 0);
});

test('focus loss beats a stale focused-window result and video replacement retires its UUID', async () => {
    const {hosts, chrome, peer} = background();
    const video = peer();
    await tick();
    const host = hosts[0], old = host.sent.at(-1).target;
    chrome.windows.onFocusChanged.fire(-1);
    await tick();
    assert.equal(host.sent.at(-1).target, '');
    assert.ok(!host.closed);
    chrome.windows.onFocusChanged.fire(4);
    await tick();
    const returned = host.sent.at(-1).target;
    assert.ok(returned && returned !== old);
    video.receive({type: 'video', target: video.target, playing: false});
    await tick();
    assert.equal(host.sent.at(-1).target, returned);
    video.receive({type: 'video', target: randomUUID(), playing: true});
    await tick();
    assert.notEqual(host.sent.at(-1).target, returned);
    host.receive({type: 'seek', id: randomUUID(), seconds: 1, target: returned});
    await tick();
    assert.ok(!video.sent.some(m => m.type === 'seek'));
});

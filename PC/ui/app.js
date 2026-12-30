'use strict';
// The menus of the phone apps for the games that are installed on this PC. Everything about files, Steam and Discord is in Program.cs:
// it posts its state here, and does what `tell` asks. The games are only started, never changed.
//
// The protocol, the same for every launcher that uses this page. Only add to it; a host ignores a command it does not know.
// Page to host, {command, ...}:
//   ready                                  once; answered with everything below
//   set {key, value}                       keep a setting
//   play {game}  choose {game}             start a game; ask for its folder            (game: 'undertale' | 'deltarune')
//   backup {game}  show {what}             zip the saves; open a folder ('backups', a game, or 'licences' if `can` has 'add')
//   restore {game}                         only if `can` has it: the host asks for a zip, asks again, backs up, then replaces the saves
//   extract {jobs: [{chapter, icons, sounds}]}   make the pictures and sounds, then post have and made
//   presence {details, state, start}       for Discord
//   icon {id}                              the window's icon, '' = the launcher's own
//   dojo {game, battles, level, ...}       only if `can` has 'dojo': our own engine fights them; answered with dojo and dojoResult
//   add {}                                 only if `can` has 'add': ask for a zip of anything the launcher knows. With files (postMessageWithAdditionalObjects): those
//   chooseFan {id}  playFan {id}           only if `can` has 'fans': ask for the folder of a fan fight; start it
// Host to page, any of these fields in one object:
//   version, settings, have [ids], made (a number), look [file names], games {id: {folder, running, chapters}}, saves {id: {name: text}},
//   discord ('off' | 'none' | 'waiting' | 'on'), builtInId, can ['restore', 'fans'],
//   times {id: {name: ms}} when each save was written, fans {id: {folder, running}}, restored (true once, after a restore),
//   busy (text while something is unpacked, '' = done),
//   dojo {running}, dojoResult {ended, won, of, seconds, hits, splits, error}; or {toast: text} alone
const $ = id => document.getElementById(id);
const tell = (command, more = {}) => window.chrome?.webview?.postMessage({ command, ...more });
const pick = list => list[Math.floor(Math.random() * list.length)];
const capital = name => name[0].toUpperCase() + name.slice(1);

const data = {}; // awards, hosts, walkers, phone, wardrobe, lines, areas, duets, moods, days, fights, battles: the lists of the phone apps, see Android/tools/shared.py
const state = { games: { undertale: {}, deltarune: {} }, saves: { undertale: {}, deltarune: {} }, settings: {}, have: [], look: [], version: '', times: {}, fans: {}, dojo: {} };
let game = 'undertale', page = null, have = new Set();

function setting(key, otherwise) { return key in state.settings ? state.settings[key] : otherwise; }
function set(key, value) { state.settings[key] = value; tell('set', { key, value }); }
const calm = () => setting('calm', false) || matchMedia('(prefers-reduced-motion: reduce)').matches;

function h(tag, props, ...children) {
    const made = document.createElement(tag);
    for (const [key, value] of Object.entries(props || {})) {
        if (key.startsWith('on')) made.addEventListener(key.slice(2), value);
        else if (key in made && key !== 'style') made[key] = value;
        else if (value !== undefined) made.setAttribute(key, value);
    }
    made.append(...children.flat().filter(child => child != null && child !== false));
    return made;
}

// ===[ Saves: SaveSummary.swift ]===

const number = line => { const n = parseFloat(line); return Number.isFinite(n) ? Math.trunc(n) : -1; };
const place = (which, room) => data.areas[which].find(([from, to]) => room >= from && room <= to)?.[2] ?? '';

function undertaleSave(text) {
    const l = (text || '').split(/\r\n|\n|\r/);
    if (l.length < 549) return null;
    const flag = i => number(l[30 + i]), save = { title: 'Save', name: l[0], level: number(l[1]), gold: number(l[10]), kills: number(l[11]), armour: number(l[29]), room: number(l[547]), seconds: Math.trunc(number(l[548]) / 30), flag };
    if (Math.min(save.level, save.kills, save.room, save.seconds) < 0) return null;
    save.place = place('undertale', save.room);
    // The game's own list of what a genocide run has done, in order; how far it must be in each area.
    const steps = [flag(202) >= 20, flag(45) === 4, flag(52) === 1, flag(53) === 1, flag(54) === 1, flag(57) === 2, flag(203) >= 16, flag(67) === 1, flag(81) === 1, flag(252) === 1,
        flag(204) >= 18, flag(251) === 1 && flag(350) === 1, flag(402) === 1, flag(397) === 1, flag(205) >= 40, flag(425) === 1];
    const first = steps.indexOf(false), done = flag(26) !== 0 ? 0 : first < 0 ? steps.length : first;
    const needed = { Ruins: 1, Snowdin: 2, Waterfall: 7, Hotland: 12, CORE: 12, 'New Home': 16 }[save.place] ?? 17;
    save.route = done >= needed ? 'Genocide so far' : save.kills === 0 ? 'No kills' : save.kills + (save.kills === 1 ? ' kill' : ' kills');
    return save;
}

function deltaruneSave(text, chapter, slot, settings) {
    const l = (text || '').split(/\r\n|\n|\r/);
    while (l.length && !l[l.length - 1].trim()) l.pop();
    if (l.length <= 100) return null;
    const save = { chapter, slot, name: l[0], gold: number(l[10]), level: number(l[12]), room: number(l[l.length - 2]), seconds: Math.trunc(number(l[l.length - 1]) / 30), finished: slot > 2 };
    if (Math.min(save.level, save.room, save.seconds) < 0) return null;
    save.title = `Chapter ${chapter}, slot ${slot % 3 + 1}${save.finished ? ', finished' : ''}`;
    save.place = save.finished ? '' : place('deltarune', save.room);
    let here = false;
    save.route = '';
    for (const line of (settings || '').split(/\r\n|\n|\r/)) {
        if (line.startsWith('[')) here = line === `[G_${chapter}_${slot}]`;
        if (here && line.startsWith('SideB=') && number(line.slice(6).replace(/"/g, '')) > 0) save.route = 'Weird route';
    }
    return save;
}

function saves(which = game) {
    const files = state.saves[which];
    if (which === 'undertale') return [undertaleSave(files.file0)].filter(Boolean);
    const list = [];
    for (let chapter = 1; chapter <= 7; chapter++) for (let slot = 0; slot < 6; slot++) list.push(deltaruneSave(files[`filech${chapter}_${slot}`], chapter, slot, files['dr.ini']));
    return list.filter(Boolean);
}
/** The one that was written last. */
function newest(which = game) {
    const list = saves(which), time = save => state.times[which]?.[save.chapter ? `filech${save.chapter}_${save.slot}` : 'file0'] || 0;
    return list.reduce((best, save) => best && time(best) > time(save) ? best : save, null);
}
const whereabouts = save => [save.chapter && `Chapter ${save.chapter}`, save.place].filter(Boolean).join(', ');
const clock = seconds => `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`;

// ===[ Achievements: what a save can prove. The rest needs the phone app, which sees the fights ]===

// Rooms of the story in order, version 1.08; the True Lab comes after all of them
const story = room => room >= 4 && room <= 223 || room >= 230 && room <= 240 ? room : room >= 243 && room <= 263 ? 231 : -1;
const undertaleProof = {
    ut_ruins: s => story(s.room) >= 6, ut_home: s => story(s.room) >= 32, ut_leave: s => story(s.room) >= 44, ut_snowdin: s => story(s.room) >= 68, ut_waterfall: s => story(s.room) >= 82,
    ut_hotland: s => story(s.room) >= 137, ut_core: s => story(s.room) >= 189, ut_newhome: s => story(s.room) >= 216, ut_corridor: s => story(s.room) >= 231,
    ut_temmie: s => s.room === 128, ut_truelab: s => s.room >= 243 && s.room <= 263,
    ut_toriel_spared: s => s.flag(45) === 5, ut_undyne_friend: s => s.flag(389) === 4, ut_onionsan: s => s.flag(496) >= 7,
    ut_peace_ruins: s => s.kills === 0 && story(s.room) >= 44, ut_peace_snowdin: s => s.kills === 0 && story(s.room) >= 82, ut_peace_waterfall: s => s.kills === 0 && story(s.room) >= 137,
    ut_peace_all: s => s.kills === 0 && s.level === 1 && story(s.room) >= 231, ut_quiet_ruins: s => s.flag(202) >= 20 && story(s.room) >= 44,
    ut_temarmor: s => s.armour === 64, ut_rich: s => s.gold >= 1000,
    ut_genocide: () => 'system_information_962' in state.saves.undertale,
};
const finished = chapter => s => s.finished && s.chapter === chapter;
const been = (chapter, where, sure = true) => s => s.chapter === chapter && (s.place === where || sure && s.finished);
const deltaruneProof = {
    dr_ch1: finished(1), dr_ch2: finished(2), dr_ch3: finished(3), dr_ch4: finished(4), dr_ch5: finished(5), dr_king: finished(1), dr_queen: finished(2), dr_tenna: finished(3), dr_titan: finished(4), dr_flowery: finished(5),
    dr_castletown: been(1, 'Castle Town'), dr_cyber: been(2, 'Cyber Field'), dr_city: been(2, 'Cyber City'), dr_green: been(3, 'Green Room', false), dr_church: been(4, 'Dark Sanctuary'), dr_garden: been(5, 'Garden'), dr_fcastle: been(5, 'Flower Castle'),
    dr_rich: s => s.gold >= 5000,
};
const takesZips = () => state.can?.includes('add'), addHint = 'Drop its zip here, or click to choose it.';
const hasDojo = () => state.can?.includes('dojo');
const secrets = ['ut_tapper', 'ut_dog', 'ut_phone', 'dr_jarona', 'dr_bouquet', 'dr_water'];
const isHere = award => award.id in undertaleProof || award.id in deltaruneProof || secrets.includes(award.id) || hasDojo() && ('dojo' in award || 'wins' in award || 'daily' in award);

function check() {
    const earned = setting('awards', {});
    const proven = [];
    for (const [proof, list] of [[undertaleProof, saves('undertale')], [deltaruneProof, saves('deltarune')]])
        for (const [id, test] of Object.entries(proof)) if (!earned[id] && list.some(test)) proven.push(id);
    unlock(proven);
}

function unlock(ids) {
    const earned = { ...setting('awards', {}) }, now = data.awards.filter(a => ids.includes(a.id) && !earned[a.id]);
    if (!now.length) return;
    for (const award of now) earned[award.id] = new Date().toISOString();
    set('awards', earned);
    if (now.length > 3) toast(`${now.length} achievements from your saves`, now[0].id);
    else for (const award of now) toast(`Achievement: ${award.title}`, award.id);
}

/** Earned, but its page was not opened since. */
const unseen = (id, kind) => setting('awards', {})[id] && !setting('seen.' + kind, {})[id];
const newAwards = (which = game) => data.awards.filter(a => a.game === which && unseen(a.id, 'awards')).length;
const newClothes = () => data.wardrobe.filter(entry => entry.award?.split('|').some(id => unseen(id, 'clothes'))).length;
const see = kind => set('seen.' + kind, Object.fromEntries(Object.keys(setting('awards', {})).map(id => [id, true])));

const toasts = [];
function toast(text, picture) {
    toasts.push([text, picture]);
    if (toasts.length === 1) nextToast();
}
function nextToast() {
    const [text, picture] = toasts[0];
    $('toast').replaceChildren(...[have.has(picture) && h('img', { src: art(picture) }), text].filter(Boolean));
    $('toast').classList.add('on');
    setTimeout(() => { $('toast').classList.remove('on'); setTimeout(() => { toasts.shift(); if (toasts.length) nextToast(); }, 500); }, 3500);
}

// ===[ Pictures and sounds from the player's games ]===

const art = id => `https://art.local/${id}.png?${state.made || 0}`;
const soundId = sound => 's' + sound.replace(' ', '_').toLowerCase(); // "5 snd_x"
const faceIds = face => { const [, sprite, ...frames] = face.split(' '); return frames.map(frame => [`talk_${sprite.toLowerCase()}_${frame}`, `${sprite} ${frame}`]); };
const faces = face => faceIds(face).map(([id]) => id).filter(id => have.has(id));

function extract() {
    const jobs = {};
    const want = (kind, id, spec) => { const [chapter, ...rest] = spec.split(' '); ((jobs[chapter] ??= { icons: new Set(), sounds: new Set() })[kind]).add(`${id} ${rest.join(' ')}`); };
    const sound = name => name && want('sounds', soundId(name), name);
    for (const award of data.awards) if (award.icon) want('icons', award.id, award.icon);
    for (const item of data.wardrobe) if (item.kind === 'icon' && item.value) want('icons', 'icon_' + item.id, item.value);
    for (const walker of data.walkers) {
        for (let i = 0; i < walker.frames; i++) want('icons', `walk_${walker.id}_${i}`, `${walker.sprite} ${i}`);
        (walker.clips || []).forEach(sound);
    }
    for (const host of Object.values(data.hosts)) {
        for (const face of [host.faces, host.reactFaces, host.stand, host.scenery].flatMap(list => list || [])) for (const [id, spec] of faceIds(face)) want('icons', id, face.split(' ')[0] + ' ' + spec);
        [host.voice, ...host.clips || [], ...host.reactClips || []].forEach(sound);
    }
    for (const call of Object.values(data.phone)) call.sounds.forEach(sound);
    for (const item of data.wardrobe) if (item.kind === 'sounds') (item.value || 'snd_squeak snd_select').split(' ').forEach(name => sound('0 ' + name));
    ['0 snd_noise', '0 snd_battlefall', '1 snd_noise', '1 snd_weaponpull_fast', '0 snd_phone'].forEach(sound);
    for (const i of [0, 1]) want('icons', 'dog' + (i + 1), `0 spr_sleepdog ${i}`);
    tell('extract', { jobs: Object.entries(jobs).map(([chapter, job]) => ({ chapter: +chapter, icons: [...job.icons].sort().join('\n'), sounds: [...job.sounds].sort().join('\n') })) });
}

const audio = new AudioContext(), buffers = {};
async function play(sound, loud = 1) {
    if (!setting('sounds', true) || running()) return false;
    const id = soundId(sound);
    if (!have.has(id)) return false;
    try {
        buffers[id] ??= fetch(`https://art.local/${id}.snd`).then(found => found.arrayBuffer()).then(bytes => audio.decodeAudioData(bytes));
        const source = audio.createBufferSource(), gain = audio.createGain();
        source.buffer = await buffers[id];
        gain.gain.value = loud * setting('effectsVolume', 80) / 100;
        source.connect(gain).connect(audio.destination);
        return new Promise(done => { voice?.stop?.(); if (loud !== 0.99) voice = source; source.onended = () => done(true); source.start(); });
    } catch { delete buffers[id]; return false; }
}
let voice = null; // whoever speaks is cut off by the next letter or clip; a blip (0.99) is not
const worn = kind => { const list = data.wardrobe.filter(item => item.kind === kind); return list.find(item => item.id === setting('wear.' + kind)) || list[0]; };
function blip(which) { play('0 ' + (worn('sounds').value || 'snd_squeak snd_select').split(' ')[which], 0.99); }

const music = new Audio();
music.loop = true;
let calling = null, fade = 0;
function song() {
    if (calling) return calling;
    const dark = game === 'deltarune' && page !== 'chooser', file = worn(dark ? 'darkSong' : 'song').value;
    if (dark) return file ? 'mus/' + file : null;
    return file || 'mus_shop.ogg';
}
const songAddress = file => file.startsWith('mus/') ? state.games.deltarune.folder && 'https://dr.local/' + file : state.games.undertale.folder && 'https://ut.local/' + file;
function tune(quiet = false) {
    const file = song(), address = !quiet && setting('music', true) && !running() && file ? songAddress(file) : null;
    clearInterval(fade);
    if (!address) { music.pause(); music.removeAttribute('src'); return; }
    const full = setting('musicVolume', 60) / 100;
    if (music.src === address) { music.volume = full; return; }
    music.src = address;
    music.volume = 0;
    music.play().catch(() => {});
    fade = setInterval(() => { music.volume = Math.min(full, music.volume + full / 20); if (music.volume >= full) clearInterval(fade); }, 75);
}
/** As in phone.json: of the sounds and the songs the first one that is there. */
async function call(sounds, songs) {
    calling = songs.find(songAddress) || null;
    tune();
    for (const sound of sounds) if (have.has(soundId(sound))) { play(sound); break; }
}

// ===[ Parts of a page ]===

const back = () => ({ chooser: null, home: 'chooser' })[page] === undefined ? open('home') : page === 'home' && open('chooser');

function item(title, action, { detail, icon, picture, mark, boxed = true, chosen = false, big = false, roomy = false, disabled = false } = {}) {
    return h('button', { className: `item ${boxed ? 'boxed' : ''} ${chosen ? 'chosen' : ''} ${big ? 'big' : ''} ${roomy ? 'roomy' : ''}`, disabled, onclick: () => { blip(1); action(); } },
        picture && have.has(picture) ? h('img', { src: art(picture), alt: '' }) : icon && h('i', { className: 'icon', style: `--i:url(data/own/${icon}.png)` }),
        h('span', {}, title, detail && h('small', {}, detail)), mark && h('em', {}, mark));
}
const toggle = (title, key, otherwise, detail, after) => item(title, () => { set(key, !setting(key, otherwise)); after?.(); render(); }, { boxed: false, detail, mark: setting(key, otherwise) ? '[ON]' : '[OFF]' });
const box = (...children) => h('div', { className: 'box' }, ...children);
const tiles = (...children) => h('div', { className: 'tiles' }, ...children);
const note = text => h('div', { className: 'note' }, text);

let typing = 0, kept = null;
/** Letters that come one by one, with whoever says them. `next` gives another line, null = leave it. */
function talk(name, line, next, { voice: sound, face = () => [], clip = () => '', by = () => null } = {}) {
    let whole = kept?.name === name, busy = false, hurried = false; // the page was only built again: the same line, at once
    if (whole) line = kept.line;
    const words = h('p'), head = h('img', { alt: '', hidden: true }), view = h('button', { className: 'item talk box', onclick: () => { if (busy) { hurried = true; return; } const other = next(line); if (other != null) say(other); } }, head, words);
    function say(text) {
        line = text;
        kept = { name, line };
        const pictures = face(line), own = clip(line), mine = ++typing, speaker = by(line), at_once = whole;
        whole = hurried = false;
        words.className = speaker?.font || '';
        words.style.color = speaker?.colour || '';
        view.setAttribute('aria-label', line);
        head.hidden = !pictures.length;
        head.onload = () => { const unit = Math.max(1, Math.floor(110 / head.naturalWidth)); head.style.width = head.naturalWidth * unit + 'px'; };
        if (pictures.length) head.src = art(pictures[0]);
        if (own && !at_once) play(own);
        let shown = at_once ? line.length : 0;
        const rest = h('span', { style: 'visibility:hidden' }); // keeps the box from growing
        const step = () => {
            if (mine !== typing || !view.isConnected && shown > 1) return;
            if (hurried) shown = line.length; // the first click shows the rest
            busy = shown < line.length;
            words.replaceChildren(line.slice(0, shown), rest);
            rest.textContent = line.slice(shown);
            if (pictures.length > 1 && shown % 3 === 0) head.src = art(pictures[shown >= line.length ? 0 : shown / 3 % pictures.length]);
            if (shown >= line.length) { if (pictures.length) head.src = art(pictures[0]); return; }
            const speaks = typeof sound === 'function' ? sound(line) : sound;
            if (speaks && !own && shown % 2 && /\p{L}/u.test(line[shown])) play(speaks, 0.6);
            // A breath after a sentence, a short one after a comma
            const ends = shown && /\s/.test(line[shown]), last = line[shown - 1];
            shown++;
            setTimeout(step, ends && '.?!'.includes(last) ? 260 : ends && last === ',' ? 140 : 45);
        };
        step();
    }
    setTimeout(() => say(line));
    return view;
}

/** The line of a conversation in duets.json with this text, and the one after it: none of both = it is no such line. */
function duet(text) {
    for (const talking of data.duets) { const at = talking.findIndex(line => line.text === text); if (at >= 0) return [talking[at], talking[at + 1]]; }
    return [];
}

/** Somebody from the games who looks after a page, see hosts.json. In the garden two of them talk to each other now and then. */
function host(name, reacts = false) {
    const guest = data.hosts[name];
    if (!guest || !faces(guest.faces[0]).length) return null;
    const flowerName = name.startsWith('garden.') && name.slice(7), said = line => flowerName ? duet(line)[0] : null;
    const find = (line, first, second) => { for (const [lines, list] of [[guest.lines, first], [guest.react, second]]) { const at = lines?.indexOf(line) ?? -1; if (at >= 0 && list?.[at]) return list[at]; } return ''; };
    const lines = guest.lines.filter(line => hasDojo() || !line.includes('Battle Dojo'));
    const next = line => {
        if (flowerName) {
            const [now, after] = duet(line);
            if (after) return after.text;
            const begins = now ? [] : data.duets.filter(talking => talking.some(one => one.who === flowerName));
            if (begins.length && Math.random() < 0.25) return pick(begins)[0].text;
        }
        return pick(lines.filter(other => other !== line));
    };
    const by = line => said(line) ? data.hosts['garden.' + said(line).who] : guest;
    if (reacts) kept = null;
    return talk(name, reacts && guest.react ? pick(guest.react) : kept?.name === name ? kept.line : mood(name) || pick(lines), next, {
        by, voice: line => by(line).voice,
        face: line => { if (flowerName) hop(said(line)?.who || flowerName); return faces(said(line)?.face || find(line, guest.faces, guest.reactFaces) || guest.faces[0]); },
        clip: line => find(line, guest.clips, guest.reactClips),
    });
}

// ===[ What the menus say about what the player did: Moods.swift, and `mood` in Menus.java ]===

let sat = 0, restored = false; // seconds played since the launcher was started
function mood(page) {
    const today = dayNumber(), now = {}, earned = setting('awards', {}), all = data.awards.filter(a => a.game === game && isHere(a)), save = newest(), day = setting('stats.day.' + game, 0);
    Object.assign(now, { sat: Math.floor(sat / 60), restored: +restored, hour: new Date().getHours(), visits: setting('visits', 0), newAwards: newAwards(), newClothes: newClothes(), met: Object.keys(setting('garden.met', {})).length, save: +!!save,
        awards: all.filter(a => earned[a.id]).length });
    now.percent = Math.floor(now.awards * 100 / Math.max(1, all.length));
    if (save) { now.minutes = Math.floor(save.seconds / 60); if (save.route === 'No kills') now.kills = 0; if (save.place) now['in.' + save.place] = 1; }
    if (hasDojo()) { const log = setting('challenge.' + game, {}); Object.assign(now, { fight: lastFight.how, tries: lastFight.tries, fell: lastFight.fell, daily: +(log.last === today), dailyRow: log.streak || 0 }); }
    if (day) now.away = Math.max(0, today - day);
    if (day >= today - 1) now.row = setting('stats.row.' + game, 0);
    const last = setting('garden.watered', 0), row = setting('garden.row', 0);
    Object.assign(now, { water: last >= today ? row : 0, dry: +(last > 0 && last < today - 1), thirsty: +(game === 'deltarune' && row > 1 && last === today - 1) });
    const said = setting('moods.said', {}), found = data.moods.find(one => one.page === page && today - (said[one.text] ?? -1000) >= one.rest && Object.entries(one.when).every(([name, [least, most]]) => now[name] >= least && now[name] <= most));
    if (found) set('moods.said', { ...said, [found.text]: today });
    return found?.text;
}

function title(text) {
    let taps = 0;
    return h('h1', { onclick: () => { blip(0); if (++taps === 10) unlock(['ut_tapper']); } }, text);
}

// ===[ The Battle Dojo: `dojo` in Menus.java, the records of Store.java, Challenge.java ]===

const lastFight = { how: 0, tries: 0, fell: 0 }; // how: 1 won, 2 won without a hit, 3 lost
const picks = { undertale: new Set(), deltarune: new Set() }, marks = [null, 'MINI', 'BOSS', 'SECRET', 'GENOCIDE'];
let fight = null, showRules = false; // the one that is being fought
const own = key => (game === 'deltarune' ? 'deltarune.dojo.' : 'dojo.') + key;
const allFights = () => data.battles[game].filter(b => game === 'undertale' || state.games.deltarune.chapters?.includes(+b.group.slice(8)));
const bossesOf = list => list.filter(b => b.kind);
const recordKey = (name, rush) => `${game}|${name}${game === 'undertale' ? '|LV ' + setting('dojo.level', 1) : ''}${rush ? setting(own('heal'), true) ? '|heal' : '|no heal' : ''}`;
const shuffle = list => { for (let i = list.length - 1; i > 0; i--) { const k = Math.floor(Math.random() * (i + 1)); [list[i], list[k]] = [list[k], list[i]]; } return list; };
// Mad Mew Mew, out of the mods folder: always alone, and in no rush, challenge or endless run
const mew = { id: -1, name: 'Mad Mew Mew', group: 'Mod', kind: 3 }, hasMewFile = () => state.can?.includes('mewmew'), hasMew = () => game === 'undertale' && hasMewFile();
const minutes = seconds => { const tenths = Math.round(seconds * 10); return `${Math.floor(tenths / 600)}:${String(Math.floor(tenths / 10) % 60).padStart(2, '0')}.${tenths % 10}`; };

function rushesOf(all) {
    const only = (kinds, group) => all.filter(b => kinds.includes(b.kind) && (!group || b.group === group)).map(b => b.id), list = { 'Main boss rush': only([2]), 'Mini-boss rush': only([1]), 'Secret boss rush': only([3]) };
    if (game === 'undertale') list['Genocide boss rush'] = only([4]);
    Object.assign(list, { 'Every boss': only([1, 2, 3, 4]), 'Main + secret bosses': only([2, 3]), 'Regular enemies': only([0]), 'Lucky five': only([0, 1, 2, 3, 4]), Everything: only([0, 1, 2, 3, 4]) });
    // In the order of the story. Not with a fight missing: its record would be for less
    const flowersThere = ['Aqua', 'Seth & Aqua', 'Blue & Yellow', 'Orange & Green', 'Pink', 'Flowery'].map(name => all.find(b => b.name === name)?.id).filter(id => id !== undefined);
    if (game === 'deltarune' && flowersThere.length === 6) list['Flower rush'] = flowersThere;
    for (const b of all) list[b.group + ' bosses'] ??= only([1, 2, 3, 4], b.group);
    return Object.fromEntries(Object.entries(list).filter(([, ids]) => ids.length));
}

function record(key) {
    const r = setting('dojo.records', {})[key], lost = r?.tries ? `${r.tries} ${r.tries === 1 ? 'try' : 'tries'}` : null;
    if (!r || !('best' in r)) return lost;
    return minutes(r.best) + (r.noHit ? ', no hits' : '') + (r.streak > 1 ? ', streak ' + r.streak : '') + (r.longest > Math.max(r.streak, 1) ? ', longest ' + r.longest : '') + (lost ? `, ${lost} since` : '');
}

/** One battle for each day and game, the same on every device: Challenge.java. */
function challengeOf(today, bosses) {
    const mix = x => { for (let i = 0; i < 2; i++) x = Math.imul(x >>> 16 ^ x, 0x45d9f3b); return (x >>> 16 ^ x) | 0; };
    const a = mix(today * 2 + (game === 'deltarune' ? 1 : 0)), b = mix(a + 1 | 0), c = mix(b + 1 | 0);
    return { boss: (a >>> 0) % bosses, rule: (b >>> 0) % 3, level: [3, 7, 11, 15, 19][(c >>> 0) % 5] };
}

function enterDojo() {
    if (setting(own('spoilers'), false)) return open('dojo');
    kept = null;
    $('page').replaceChildren(h('div', { className: 'column' }, box(h('p', { style: 'margin:0' }, 'Spoilers ahead: the battle list names bosses from the whole game.')), item('Show battles', () => { set(own('spoilers'), true); open('dojo'); }), item('Not yet', () => open('home'))));
    document.querySelector('.item').focus();
}

/** `run`: battles, and what is not as the rules say. */
function toBattle(run) {
    if (running()) return;
    const worn_ = worn('soul').value, soul = !worn_ ? 0 : worn_ === 'rainbow' ? -1 : parseInt(worn_, 16);
    fight = { game, level: setting('dojo.level', 1), heal: setting(own('heal'), true), practice: setting('dojo.practice', 0), slow: setting('dojo.slow', false), hits: setting('dojo.hits', 0), noItems: setting('dojo.noItems', false), fast: setting('dojo.fast', false), ...run };
    const known = setting('dojo.records', {})[fight.title];
    tune(true);
    tell('dojo', { ...fight, soul, mewSkin: setting('extras.mewSkin', state.can.includes('mewPicture') ? 3 : 0), calm: setting('calm', false), music: setting('musicVolume', 60), effects: setting('effectsVolume', 80), splits: setting('dojo.splits', true),
        best: !fight.practice && !fight.slow && !fight.shuffled && known?.splits || [] });
}

/** What to tell the player after it. */
function fought(result) {
    const run = fight, lines = [];
    fight = null;
    if (!run) return;
    if (result.error) { toast(result.error); return; }
    const practice = run.practice !== 0 || run.slow, complete = result.of > 0 && result.won === result.of;
    if (!result.ended) return; // left by the pause menu or the window's cross
    if (!practice) {
        const before = setting('dojo.records', {})[run.title]?.tries || 0;
        Object.assign(lastFight, complete ? { how: result.hits ? 1 : 2, tries: 0, fell: before ? before + 1 : 0 } : { how: 3, tries: before + 1, fell: 0 });
    }
    if (run.endless) {
        const best = setting(run.endless, 0);
        lines.push(result.won === 1 ? '1 fight won before the end.' : `${result.won} fights won before the end.`);
        if (practice) lines.push('Practice is not recorded.');
        else if (result.won > best) { set(run.endless, result.won); lines.push(best ? `New best! Before: ${best}` : 'That is one to beat.'); } else if (best) lines.push(`Best: ${best}`);
    } else {
        if (complete) {
            lines.push(result.of === 1 ? 'You won!' : `You won all ${result.of} fights!`, 'Time ' + minutes(result.seconds));
            if (!result.hits && !practice) lines.push('No hits taken!');
        } else if (result.of > 1) lines.push(`You won ${result.won} of ${result.of} fights.`);
        if (practice) { if (complete) lines.push('Practice is not recorded.'); } else if (run.title) {
            const records = { ...setting('dojo.records', {}) }, r = { ...records[run.title] };
            if (complete) {
                if ('best' in r) lines.push(result.seconds < r.best ? `New best! Before: ${minutes(r.best)}` : `Best: ${minutes(r.best)}`);
                if (result.of > 1 && !(result.seconds >= r.best)) { if (run.shuffled) delete r.splits; else r.splits = result.splits; }
                if (r.tries) lines.push(`It took ${r.tries + 1} tries`);
                delete r.tries;
                const streak = (r.streak || 0) + 1;
                Object.assign(r, { best: Math.min(r.best ?? Infinity, result.seconds), noHit: !!r.noHit || !result.hits, wins: (r.wins || 0) + 1, streak, longest: Math.max(streak, r.longest || 0) });
                if (streak > 1) lines.push(`${streak} wins in a row`);
            } else Object.assign(r, { streak: 0, tries: (r.tries || 0) + 1 });
            records[run.title] = r;
            set('dojo.records', records);
        }
    }
    if (run.challenge && complete) {
        const log = setting('challenge.' + run.game, {});
        if (run.challenge > (log.last || 0)) set('challenge.' + run.game, { streak: log.last === run.challenge - 1 ? (log.streak || 0) + 1 : 1, total: (log.total || 0) + 1, last: run.challenge });
        lines.push('Challenge of the day: done.');
    } else if (run.hits && result.hits >= run.hits) lines.unshift(`That was hit number ${run.hits}.`);
    said = lines;
    game = run.game;
    if (page !== 'dojo') open('dojo'); else { kept = null; render(true); }
    // checkDojo of Store.java
    unlock(data.awards.filter(award => {
        const won = Object.entries(setting('dojo.records', {})).filter(([key, r]) => key.startsWith(award.game + '|') && r.wins).map(([key, r]) => [key.split('|')[1], r]);
        return award.dojo && won.some(([name, r]) => (name === award.dojo || name.endsWith(': ' + award.dojo)) && (!award.noHit || r.noHit))
            || award.daily && (setting('challenge.' + award.game, {}).total || 0) >= award.daily || award.wins && new Set(won.map(([name]) => name)).size >= award.wins;
    }).map(award => award.id));
}
let said = null; // of the last fight, on top of the page until it is left

function dojoPage() {
    const all = allFights(), listed = hasMew() ? [mew, ...all] : all, rushes = rushesOf(all), bosses = bossesOf(all), picked = picks[game], today = dayNumber(), log = setting('challenge.' + game, {}), row = log.last >= today - 1 ? log.streak : 0, dark = game === 'deltarune';
    const again = () => render(), same = ids => ids.length === picked.size && ids.every(id => picked.has(id)), rushName = Object.keys(rushes).find(name => name !== 'Lucky five' && same(rushes[name]));
    const begin = () => {
        if (!picked.size) return;
        const order = rushName ? [...rushes[rushName]] : [...picked].sort((a, b) => a - b), shuffled = setting(own('shuffle'), false), only = picked.size === 1 && listed.find(b => picked.has(b.id));
        toBattle({ battles: shuffled ? shuffle(order) : order, shuffled, title: only ? recordKey(`${only.group}: ${only.name}`) : rushName && recordKey(rushName, true) });
    };
    const choice = (name, key, otherwise, options) => { const now = options.findIndex(([value]) => value === setting(key, otherwise)); return item(name, () => { set(key, options[(now + 1) % options.length][0]); again(); }, { boxed: false, mark: options[Math.max(0, now)][1] }); };
    const rules = [!dark && 'LV ' + setting('dojo.level', 1), setting(own('heal'), true) ? 'healing between fights' : 'no healing', setting(own('shuffle'), false) && 'random order', setting('dojo.practice', 0) && 'practice', setting('dojo.slow', false) && 'slow motion',
        setting('dojo.hits', 0) && `${setting('dojo.hits', 0)} hits`, setting('dojo.noItems', false) && 'no items', setting('dojo.fast', false) && '1.5x speed'].filter(Boolean).join(', ');
    const parts = [title('BATTLE DOJO'), item('Back', back), said && box(h('p', { style: 'white-space:pre-wrap;margin:0;color:var(--yellow)' }, said.join('\n'))), host(dark ? 'dojo.deltarune' : 'dojo')];
    if (running() === 'dojo') return [...parts, note('A fight is running.')];
    if (bosses.length) {
        const daily = challengeOf(today, bosses.length), boss = bosses[daily.boss];
        parts.push(h('h2', {}, 'Challenge of the day'), box(item(boss.name, () => toBattle({ battles: [boss.id], level: daily.level, hits: daily.rule === 0 ? 3 : 0, noItems: daily.rule === 1, fast: daily.rule === 2, practice: 0, slow: false, challenge: today }),
            { detail: ['Three hits end it', 'No items', '1.5x speed'][daily.rule] + (dark ? '' : ', LV ' + daily.level) })), note((log.last === today ? 'Done today. ' : '') + (log.total || 0) + ' won' + (row > 1 ? `, ${row} days in a row` : '')));
    }
    parts.push(box(item(picked.size ? 'Start' : 'Pick a rush or a fight', begin, { roomy: !!picked.size, icon: picked.size ? 'icon_play' : null, disabled: !picked.size, detail: picked.size ? `${rushName ? rushName + ', ' : ''}${picked.size} ${picked.size === 1 ? 'fight' : 'fights'}` : null }),
        !!picked.size && item('Clear', () => { picked.clear(); again(); }), item('Rules', () => { showRules = !showRules; again(); }, { boxed: false, detail: rules, mark: showRules ? '[-]' : '[+]' }),
        picked.has(mew.id) && choice('Her look', 'extras.mewSkin', state.can.includes('mewPicture') ? 3 : 0, [[0, 'Random'], [1, 'Original (white)'], [2, 'Coloured'], ...state.can.includes('mewPicture') ? [[3, 'Detailed']] : []]),
        ...showRules ? [!dark && choice('Your LV', 'dojo.level', 1, Array.from({ length: 20 }, (_, i) => [i + 1, 'LV ' + (i + 1)])), toggle('Heal between fights', own('heal'), true), toggle('Random order', own('shuffle'), false), toggle('Show times in a rush', 'dojo.splits', true, 'After each fight, beside your best run.'),
            choice('Practice', 'dojo.practice', 0, [[0, 'Off'], [1, 'No damage'], [2, 'Endless HP']]), toggle('Slow motion', 'dojo.slow', false), choice('Hits until it is over', 'dojo.hits', 0, [[0, 'As many as you can take'], [3, 'Three'], [1, 'One']]), toggle('No items', 'dojo.noItems', false), toggle('1.5x speed', 'dojo.fast', false)] : []),
        note((setting('dojo.practice', 0) || setting('dojo.slow', false) ? 'Practice is not recorded. ' : '') + (picked.has(mew.id) ? 'Mad Mew Mew: W A S D moves the blue half, I J K L or the right stick the red half, the arrows both. ' : '') + 'In a fight: arrows, Z, X and C, or a controller. Esc pauses, Tab is fast-forward, F4 fills the screen.'));
    if (bosses.length > 1) {
        const key = 'dojo.endless.' + recordKey('bosses', true), best = setting(key, 0);
        parts.push(h('h2', {}, 'Endless'), box(item('Until you fall', () => {
            const order = [];
            while (order.length < 100) { const next = shuffle(bosses.map(b => b.id)); if (order.at(-1) === next[0]) next.reverse(); order.push(...next); } // no boss twice in a row
            toBattle({ battles: order.slice(0, 100), shuffled: true, endless: key });
        }, { detail: 'Random bosses, one after the other' + (best ? `\nBest: ${best} won` : '') })));
    }
    parts.push(h('h2', {}, 'Rushes'), box(...Object.entries(rushes).map(([name, ids]) => { const lucky = name === 'Lucky five', best = !lucky && record(recordKey(name, true));
        return item(name, () => { picked.clear(); (lucky ? shuffle([...ids]).slice(0, 5) : ids).forEach(id => picked.add(id)); again(); toStart(); }, { boxed: false, chosen: rushName === name, detail: lucky ? 'Five random fights' : `${ids.length} fights${best ? ': ' + best : ''}` }); })));
    for (const group of new Set(listed.map(b => b.group))) parts.push(h('h2', {}, group), box(...listed.filter(b => b.group === group).map(b => item((picked.has(b.id) ? '* ' : '') + b.name,
        () => { if (!picked.delete(b.id)) { b === mew ? picked.clear() : picked.delete(mew.id); picked.add(b.id); } again(); }, { boxed: false, chosen: picked.has(b.id), detail: record(recordKey(`${b.group}: ${b.name}`)), mark: marks[b.kind] }))));
    return parts;
}
/** After a rush was picked, up to its Start. */
const toStart = () => document.querySelector('.roomy')?.focus();

// ===[ The pages ]===

const names = { undertale: 'UNDERTALE', deltarune: 'DELTARUNE', dojo: 'The Battle Dojo' }; // and the fan fights
const running = () => ['undertale', 'deltarune'].find(which => state.games[which].running) || Object.keys(state.fans).find(id => state.fans[id].running) || (state.dojo.running ? 'dojo' : null);
// Surprises.java: where a save is, among the pictures there are
const sceneOf = { Ruins: 'ruins', 'New Home': 'ruins', Snowdin: 'snow', 'Cold Place': 'snow', Waterfall: 'marsh', Hotland: 'forge', CORE: 'forge', 'True Lab': 'forge', Garden: 'marsh', 'Flower Castle': 'marsh' };
const scenes = { chooser: 'cave', home: () => sceneOf[newest()?.place] || (game === 'undertale' ? 'cave' : 'forge'), fans: 'ruins', dojo: 'forge', awards: 'snow', wardrobe: 'marsh', garden: 'marsh', saves: 'ruins', settings: 'marsh', phone: 'cave' };
let flower = 'flowery', reacted = false, dialled = '', heard = '', dogHere = Math.random() < 1 / 30;
const homeLine = () => {
    const now = new Date(), day = (now.getMonth() + 1) * 100 + now.getDate(), luck = 1 + Math.floor(Math.random() * 100), dark = game === 'deltarune';
    if (luck === 33 || luck === 34) return data.days.ring;
    if (luck === 66) return '* ...';
    if (luck === 61) return '* (Someone was just here.)';
    const texts = data.days.days[day], special = texts && texts[dark ? 0 : texts.length - 1];
    return special || (now.getHours() < 5 ? data.days.late : pick(data.lines));
};
const hasGarden = () => data.hosts['garden.aqua'].stand.some(stand => faces(stand).length);

const pages = {
    chooser: () => [title('GAMES'),
        ...['undertale', 'deltarune'].map(which => state.games[which].folder
            ? item(names[which], () => { game = which; set('last', which); open('home'); }, { big: true, detail: running() === which ? 'Running' : setting('last') === which ? 'Last played' : null, chosen: setting('last') === which })
            : item(names[which], () => tell('choose', { game: which }), { big: true, detail: 'Not found in Steam. ' + (takesZips() ? addHint : 'Click to choose its folder.') })),
        takesZips() && item('Add a zip', () => tell('add'), { detail: 'Fan fights, Mad Mew Mew, saves. You can also drop it anywhere.' })],

    home: () => {
        const other = running(), save = newest(), fresh = many => many ? `${many} new` : null, begins = homeLine();
        return [title(names[game]), box(
            item(other ? `${names[other]} is running` : 'Play', begin, { icon: 'icon_play', roomy: true, disabled: !!other, detail: save && `${save.name}   LV ${save.level}   ${clock(save.seconds)}${whereabouts(save) && '\n' + whereabouts(save)}` }),
            tiles(hasDojo() && item('Battle Dojo', enterDojo, { icon: 'icon_dojo' }), item('Saves', () => open('saves'), { icon: 'icon_saves' }),
                item('Achievements', () => open('awards'), { icon: 'icon_awards', mark: fresh(newAwards()) }),
                item('Wardrobe', () => open('wardrobe'), { icon: 'icon_wardrobe', mark: fresh(newClothes()) }),
                game === 'deltarune' && hasGarden() && item('Garden', () => { flower = pick(flowers)[0]; open('garden'); }, { icon: 'icon_flower' }),
                item('Settings', () => open('settings'), { icon: 'icon_settings' }),
                state.can?.includes('fans') && item('Fan Fights', () => open('fans'), { icon: 'icon_dojo' })),
            item('Games', () => open('chooser'))),
        talk('home', begins === data.days.ring || kept?.name === 'home' ? begins : mood('home') || begins, line => { if (line === data.days.ring) { dialled = ''; heard = '* (A dialling tone.)'; open('phone'); return null; } let next; do next = homeLine(); while (next === line); return next; }),
        dogHere && have.has('dog1') && dog()];
    },

    dojo: () => dojoPage(),

    fans: () => [title('FAN FIGHTS'), item('Back', back), note("Boss fights made by fans, here with their creators' permission. Each is a game of its own, with its own saves."),
        box(...data.fights.map(fight => {
            const mine = state.fans[fight.id] || {}, other = running();
            return mine.folder ? item(mine.running ? `${fight.name} is running` : fight.name, () => { if (!fight.internalName && !confirm('This fight has flashing lights and disturbing pictures. Its loading takes a moment.\n\nStart it?')) return; tune(true); tell('playFan', { id: fight.id }); setTimeout(() => { if (!running()) tune(); }, 4000); }, { icon: 'icon_dojo', roomy: true, disabled: !!other, detail: fight.detail })
                : item(`Add ${fight.name}`, () => tell('chooseFan', { id: fight.id }), { roomy: true, detail: fight.detail + '\n' + (takesZips() ? addHint : 'Click to choose its folder.') });
        })),
        note(takesZips() ? 'These are your own copies.' : 'These are your own copies. If you have a zip, unpack it first, then choose the folder with data.win in it. To choose another folder later, use Settings.')],

    awards: () => {
        const earned = setting('awards', {}), all = data.awards.filter(a => a.game === game), here = all.filter(isHere), phone = all.filter(a => !isHere(a));
        const row = award => { const got = earned[award.id], secret = award.hidden && !got; return item(secret ? '???' : award.title, () => {}, { boxed: false, chosen: !!got, detail: secret ? 'A secret' : award.text, picture: got && award.id, icon: got ? 'icon_awards' : 'icon_lock', mark: got ? '*' : null }); };
        return [title('ACHIEVEMENTS'), item('Back', back), host(game === 'undertale' ? 'awards' : 'awards.deltarune'),
            box(h('div', { style: 'color:var(--yellow);font-size:28px' }, `${here.filter(a => earned[a.id]).length} of ${here.length}`)),
            note('These are read from your saves, also from before you had this launcher. Save in the game and they turn up here.'),
            h('h2', {}, 'Your numbers'), box(...numbers(game).map(([what, much]) => h('div', { className: 'stat' }, h('span', {}, what), h('b', {}, much)))),
            note('They count while the game runs and this launcher is open.'), box(...here.map(row)),
            ...phone.length ? [h('h2', {}, 'Only in the phone app'), note('It runs the story itself, so it can see what happens in it. A save cannot show that.'), box(...phone.map(row))] : []];
    },

    wardrobe: () => {
        const earned = setting('awards', {}), kinds = [['icon', "Window's icon"], ['soul', "Soul's colour"], ['backdrop', 'Backdrop'], ['song', "Song of UNDERTALE's menus"], ['darkSong', "Song of DELTARUNE's menus"], ['sounds', 'Sounds of the menus']];
        const free = entry => { if (setting('wardrobe.given', {})[entry.code]) return null; const awards = data.awards.filter(a => entry.award?.split('|').includes(a.id)); return awards.some(a => earned[a.id] || !isHere(a)) ? null : awards[0]; };
        const possible = entry => entry.kind !== 'backdrop' || !entry.value || entry.value === 'black' || lookFor(entry.value);
        const reacts = reacted;
        reacted = false;
        return [title('WARDROBE'), item('Back', back), host(game === 'deltarune' && faces(data.hosts['wardrobe.deltarune'].faces[0]).length ? 'wardrobe.deltarune' : 'wardrobe', reacts),
            ...kinds.flatMap(([kind, name]) => [h('h2', {}, name), box(...data.wardrobe.filter(entry => entry.kind === kind && possible(entry)).map(entry => {
                const award = free(entry), mine = worn(kind) === entry;
                return item(award ? '???' : entry.name, () => { if (award) return; reacted = true; set('wear.' + kind, entry.id); dress(); tune(); render(); if (kind === 'sounds') blip(1); },
                    { boxed: false, chosen: mine, mark: mine ? '*' : null, detail: award && setting('workshop', false) ? `${entry.name}: call ${entry.code}` : award ? `For "${award.title}": ${award.text}` : null, picture: kind === 'icon' && !award && 'icon_' + entry.id, icon: award ? 'icon_lock' : null });
            }))])];
    },

    garden: () => {
        const met = setting('garden.met', {}), today = dayNumber(), last = setting('garden.watered', 0), row = setting('garden.row', 0);
        const happy = watered;
        watered = false;
        const water = () => {
            const now = wateredRow(last, row, today);
            set('garden.watered', today);
            set('garden.row', now);
            watered = true;
            render();
            document.querySelector('.stage .chosen')?.focus();
            if (now >= 7) unlock(['dr_water']);
        };
        return [title('GARDEN'), item('Back', back), h('div', { className: 'visit' }, stage(met, happy), host('garden.' + flower)), note(`${Object.keys(met).length} of ${flowers.length} visited`),
            last === today ? note(row === 1 ? 'Watered today.' : `Watered ${row} days in a row.`) : item('Water the flowers', water)];
    },

    saves: () => [title('SAVES'), item('Back', back), host(game === 'undertale' ? 'saves' : 'saves.deltarune'),
        ...saves().map(save => box(h('div', { className: 'save' }, h('b', {}, save.name), h('b', {}, 'LV ' + save.level), h('b', {}, clock(save.seconds)), save.place && h('div', {}, save.place), h('small', {}, [save.title, save.route].filter(Boolean).join(', '))))),
        !saves().length && box('No saves yet. They appear here once you save in the game.'),
        box(item('Back up saves', () => tell('backup', { game }), { icon: 'icon_saves' }), state.can?.includes('restore') && item('Restore a backup', () => tell('restore', { game }), { disabled: !!state.games[game].running }),
            item('Open the backups', () => tell('show', { what: 'backups' })), item('Open the saves', () => tell('show', { what: game }))),
        note('A backup is a zip with a copy of every save. The Android app takes it as it is; for the iPhone, unpack it first. ' +
            (state.can?.includes('restore') ? 'This launcher changes your saves only when you restore a backup. It backs up the ones you have first.' : 'This launcher never changes your saves.'))],

    settings: () => {
        const slider = (name, key, otherwise) => h('label', { className: 'item', tabIndex: 0 }, h('span', {}, name), h('input', { type: 'range', min: 0, max: 100, value: setting(key, otherwise), oninput: event => { set(key, +event.target.value); tune(); } }));
        return [title('SETTINGS'), item('Back', back), host('settings'),
            h('h2', {}, 'Sound'), box(slider('Music', 'musicVolume', 60), slider('Effects', 'effectsVolume', 80), toggle('Menu music', 'music', true, null, tune), toggle('Menu sounds', 'sounds', true)),
            h('h2', {}, 'Picture'), box(toggle('Calm menus', 'calm', false, 'No petals, no snow, nobody walking by.')),
            h('h2', {}, 'Discord'), box(toggle('Show what I play', 'discord', true, { off: 'Off', none: 'It needs an application ID first, see below.', waiting: 'Discord is not running.', on: 'Connected' }[state.discord] || '', presence),
                !state.builtInId && h('label', { className: 'item', tabIndex: 0 }, h('span', {}, 'Application ID'), h('input', { type: 'text', value: setting('discordId', ''), placeholder: '17 to 20 digits', maxLength: 20, onchange: event => { set('discordId', event.target.value.replace(/\D/g, '')); presence(); } }))),
            note('Friends see the game, the area and your LV, or the page of the menus. Never the name in your save.'),
            h('h2', {}, takesZips() ? 'Games and extras' : 'Games'), box(...['undertale', 'deltarune'].map(which => item(names[which], () => tell('choose', { game: which }), { boxed: false, detail: state.games[which].folder || 'Not found. ' + (takesZips() ? addHint : 'Click to choose its folder.'), mark: '>' })),
                ...state.can?.includes('fans') ? data.fights.map(fight => item(fight.name, () => tell('chooseFan', { id: fight.id }), { boxed: false, detail: state.fans[fight.id]?.folder || 'Not added. ' + (takesZips() ? addHint : 'Click to choose its folder.'), mark: '>' })) : [],
                takesZips() && item('Add a zip', () => tell('add'), { boxed: false, detail: hasMewFile() ? 'A game, a fan fight or saves.' : 'A game, a fan fight, Mad Mew Mew or saves.', mark: '>' })),
            note(`Version ${state.version}. A fan-made launcher, not by the makers of the games. It needs your own copies and never changes them.`), takesZips() && item('Licences', () => tell('show', { what: 'licences' }))];
    },

    phone: () => {
        const press = key => {
            if (key === 'C') dialled = '';
            else if (key !== 'Call') { if (dialled.length < 4) dialled += key; }
            else if (dialled.length < 4) heard = '* (It wants four digits.)';
            else {
                const found = data.phone[dialled], answered = { ...setting('phone', {}) };
                workshop(dialled).then(line => { if (line) { heard = line; render(); } });
                heard = found?.text || '* It rings for a long time.\n* Nobody picks up.';
                call(found?.sounds || ['0 snd_phone'], found?.songs || []);
                if (found) { answered[dialled] = true; set('phone', answered); }
                if (Object.keys(answered).length >= 3) unlock(['ut_phone']);
                if (dialled === '5276') unlock(['dr_jarona']);
                dialled = '';
            }
            render();
        };
        return [title('PHONE'), item('Hang up', back), box(h('div', { className: 'number' }, dialled.padEnd(4, '-')), h('div', { className: 'keys' }, ...['1', '2', '3', '4', '5', '6', '7', '8', '9', 'C', '0', 'Call'].map(key => item(key, () => press(key))))), box(h('p', { style: 'white-space:pre-wrap;margin:0' }, heard))];
    },
};

// Workshop in Wardrobe.swift
let trail = '';
async function workshop(number) {
    trail = (trail + number).slice(-12);
    if (!setting('workshop', false)) {
        if (trail.length < 12) return null;
        let bytes = new TextEncoder().encode(trail);
        for (let i = 0; i < 5000; i++) bytes = await crypto.subtle.digest('SHA-256', bytes);
        if ([...new Uint8Array(bytes)].map(byte => byte.toString(16).padStart(2, '0')).join('') !== (await (await fetch('data/workshop.txt')).text()).trim()) return null;
        set('workshop', true);
        return '* (Click.)\n* The workshop is open. What is locked in the wardrobe shows its number there: call it.\n* 8000 gives everything. 8999 takes it all back and closes the workshop.';
    }
    if (number === '8999') { set('wardrobe.given', {}); set('workshop', false); return '* (Click.)\n* The workshop is closed.'; }
    const got = data.wardrobe.filter(entry => number === '8000' || number === entry.code);
    if (!got.length) return null;
    set('wardrobe.given', { ...setting('wardrobe.given', {}), ...Object.fromEntries(got.map(entry => [entry.code, true])) });
    return `* (Click.)\n* ${number === '8000' ? 'Everything in the wardrobe' : got[0].name} is yours.`;
}

function dog() {
    const picture = h('img', { src: art('dog1'), alt: '', height: 60 });
    const sleeping = setInterval(() => { if (!picture.isConnected) return clearInterval(sleeping); picture.src = art(picture.src.includes('dog1') ? 'dog2' : 'dog1'); }, 700);
    return h('button', { className: 'dog item', style: 'width:auto', 'aria-label': 'A sleeping dog', onclick: event => { dogHere = false; event.currentTarget.remove(); play('0 snd_pombark'); unlock(['ut_dog']); } }, picture);
}

// GardenStage in GardenView.swift: where the feet are, in the game's pixels, 320 wide
const flowers = [['green', 58, 176], ['yellow', 126, 176], ['flowery', 194, 176], ['blue', 262, 176], ['aqua', 42, 252], ['orange', 121, 252], ['seth', 199, 252], ['pink', 278, 252]];
const unitOfStage = () => Math.max(1, Math.floor(Math.min((innerWidth - 400) / 324, (innerHeight - 200) / 276)));
let speaker = '', watered = false;
/** Whoever speaks hops. */
function hop(name) {
    speaker = name;
    for (const one of document.querySelectorAll('.stage .item')) one.classList.toggle('speaking', one.dataset.who === name);
}
// Surprises.java: the garden's sky by the hour, and the days in a row that it was watered
const sky = hour => hour >= 7 && hour < 17 ? 'day' : hour >= 5 && hour < 21 ? 'dusk' : 'night';
const dayNumber = (now = new Date()) => Math.floor((now.getTime() - now.getTimezoneOffset() * 60000) / 86400000);
const wateredRow = (last, row, today) => last === today ? row : last === today - 1 ? row + 1 : 1;

function stage(met, happy = false) {
    const unit = unitOfStage(), hour = sky(new Date().getHours()), view = h('div', { className: `stage ${hour} ${happy ? 'happy' : ''}`, style: `width:${320 * unit + 8}px;height:${276 * unit}px` });
    view.dataset.unit = unit;
    const put = (id, x, feet) => { const picture = h('img', { alt: '', src: art(id) }); picture.onload = () => { const side = picture.naturalWidth * unit; Object.assign(picture.style, { width: side + 'px', left: x * unit - side / 2 + 'px', top: feet * unit - side + 'px' }); }; view.append(picture); };
    if (hour === 'night') for (let i = 0; i < 90; i++) // stars, some of which twinkle
        view.append(h('i', { className: i % 5 ? 'star' : 'star twinkle', style: `left:${(i * i * 53 + i * 71) % 320 * unit}px;top:${(i * i * 29 + i * 17) % 150 * unit}px;width:${unit}px;height:${unit}px;animation-delay:${i % 7 * 0.4}s` }));
    const [tree, field] = data.hosts['garden.flowery'].scenery.map(name => faces(name)[0]);
    if (tree) put(tree, 160, 172);
    if (field) put(field, 160, 318);
    view.append(h('div', { className: 'tint' })); // over the tree and the field, not over the flowers
    for (const [name, x, feet] of flowers) {
        const stand = faces(data.hosts['garden.' + name].stand[0]), picture = h('img', { alt: '', src: stand.length ? art(stand[0]) : '' });
        picture.onload = () => { picture.style.width = picture.naturalWidth * unit + 'px'; };
        if (stand.length > 1) { const beat = setInterval(() => { if (!picture.isConnected) return clearInterval(beat); picture.src = art(stand[Math.floor(Date.now() / 500) % stand.length]); }, 500); }
        const one = h('button', { className: `item ${met[name] ? 'met' : ''} ${name === flower ? 'chosen' : ''} ${name === speaker ? 'speaking' : ''}`, style: `left:${(x - 38) * unit}px;top:${(feet + 14 - 74) * unit}px;width:${76 * unit}px;height:${74 * unit}px`, onclick: () => { blip(1); flower = name; visit(); render(); } }, picture, h('span', {}, capital(name)));
        one.dataset.who = name;
        view.append(one);
    }
    return view;
}
function visit() {
    speaker = flower;
    const met = { ...setting('garden.met', {}), [flower]: true };
    set('garden.met', met);
    calling = data.hosts['garden.' + flower].song;
    tune();
    if (flowers.every(([name]) => met[name])) unlock(['dr_bouquet']);
    presence();
}
addEventListener('resize', () => { const old = document.querySelector('.stage'); if (old && +old.dataset.unit !== unitOfStage()) old.replaceWith(stage(setting('garden.met', {}))); });

// ===[ Time played: how long a game ran while the launcher was open ]===

let counted = Date.now(), played = [];
function count() {
    // A gap of more than a minute and a half is a PC that slept, not play; less than nothing is a clock set back
    const now = Date.now(), seconds = Math.max(0, Math.min(now - counted, 90000)) / 1000, today = dayNumber();
    counted = now;
    if (played.length) sat += seconds;
    for (const which of played) {
        set('stats.time.' + which, Math.round((setting('stats.time.' + which, 0) + seconds) * 10) / 10);
        if (setting('stats.day.' + which, 0) !== today) { set('stats.row.' + which, setting('stats.day.' + which, 0) === today - 1 ? setting('stats.row.' + which, 0) + 1 : 1); set('stats.days.' + which, setting('stats.days.' + which, 0) + 1); set('stats.day.' + which, today); }
    }
    played = ['undertale', 'deltarune'].filter(which => state.games[which].running);
}
function numbers(which) {
    const minutes = Math.floor(setting('stats.time.' + which, 0) / 60);
    return [['Time played', `${Math.floor(minutes / 60)} h ${minutes % 60} min`], ['Days played', String(setting('stats.days.' + which, 0))]];
}

// ===[ Showing them ]===

function open(name) {
    if (page === 'phone' || page === 'garden') calling = null;
    if (page === 'awards') see('awards');
    if (page === 'wardrobe') see('clothes');
    if (page === 'dojo') said = null;
    kept = null;
    page = name;
    $('page').scrollTop = 0;
    if (name === 'garden') visit();
    render(true);
    dress();
    tune();
    presence();
}

function render(fresh = false) {
    const column = h('div', { className: 'column' + (page === 'garden' ? ' wide' : '') }, ...pages[page]()), old = [...document.querySelectorAll('.item')].indexOf(document.activeElement);
    typing++;
    $('page').replaceChildren(column);
    const all = [...column.querySelectorAll('.item')];
    (page === 'garden' && fresh && column.querySelector('.stage .chosen') || all[fresh ? (page === 'home' || page === 'chooser' ? 0 : 1) : old] || all[0])?.focus({ preventScroll: !fresh });
}

const lookFor = name => name.startsWith('wall') ? state.look.includes(`game_wall_area${name.slice(4)}.png`) && `https://look.local/game_wall_area${name.slice(4)}.png`
    : state.look.includes(`game_scene_${name}.png`) ? `https://look.local/game_scene_${name}.png` : ['cave', 'snow', 'marsh', 'forge'].includes(name) && `data/own/scene_${name}.png`;

function dress() {
    const soul = worn('soul').value, backdrop = worn('backdrop').value, own = scenes[page], name = backdrop || (typeof own === 'function' ? own() : own);
    document.documentElement.style.setProperty('--soul', soul && soul !== 'rainbow' ? '#' + soul : '#f01838');
    document.body.className = [soul === 'rainbow' && 'rainbow', calm() && 'calm'].filter(Boolean).join(' ');
    const address = name === 'black' ? null : lookFor(name) || lookFor('cave');
    $('scene').className = name.startsWith('wall') ? 'wall' : '';
    $('scene').style.backgroundImage = address ? `url(${address})` : 'none';
    tell('icon', { id: worn('icon').value ? 'icon_' + worn('icon').id : '' });
}

function begin() {
    if (running() || !$('start').hidden) return;
    const from = document.activeElement?.getBoundingClientRect?.(), dark = game === 'deltarune';
    if (calm() || !from) { tune(true); tell('play', { game }); return; }
    const overlay = $('start'), heart = overlay.firstElementChild, began = performance.now(), x = from.left - 16, y = from.top + from.height / 2;
    overlay.hidden = false;
    tune(true);
    for (let i = 0; i < 3; i++) setTimeout(() => play(dark ? '1 snd_noise' : '0 snd_noise'), i * 167);
    setTimeout(() => play(dark ? '1 snd_weaponpull_fast' : '0 snd_battlefall'), 500);
    const step = () => {
        const time = (performance.now() - began) / 1000, fall = Math.min(1, Math.max(0, (time - 0.5) / 0.4));
        heart.style.opacity = time >= 0.5 || Math.floor(time * 10) % 2 === 0 ? 1 : 0;
        heart.style.left = x + (innerWidth / 2 - x) * fall + 'px';
        heart.style.top = y + (innerHeight * 0.8 - y) * fall + 'px';
        if (time < 1.05) return requestAnimationFrame(step);
        tell('play', { game });
        setTimeout(() => { overlay.hidden = true; if (!running()) tune(); }, 4000); // Steam takes a moment
    };
    step();
}

// ===[ What moves behind and in front: Liveliness.swift ]===

function season() {
    if (page === 'garden') return 'blossom';
    const now = new Date(), day = (now.getMonth() + 1) * 100 + now.getDate();
    if (day >= 1224 && day <= 1226) return 'snow';
    if (day === 1231 || day === 101 || day === 1031 && game === 'deltarune') return 'confetti';
    if (day === 915) return 'petals';
    return day >= 1025 && day <= 1031 ? 'bats' : null;
}
const colours = { snow: ['#fff'], petals: ['#ffd640', '#ffee90'], blossom: ['#ff7898', '#ffb4c8'], bats: ['#a070e0'], confetti: ['#f01838', '#ff8c1e', '#ffe040', '#30d050', '#40d8f0', '#3c6cff', '#d050e0'] };
const bat = [['#.......#', '##.#.#.##', '#########', '..#####..', '....#....'], ['...#.#...', '..#####..', '.#######.', '##.###.##', '#...#...#']];
function weather() {
    const canvas = $('weather'), kind = calm() || document.hidden ? null : season(), w = canvas.width = innerWidth, height = canvas.height = innerHeight, time = Date.now() / 1000 % 100000;
    if (!kind) return;
    const draw = canvas.getContext('2d'), square = (x, y, a, b) => draw.fillRect(Math.round(x / 3) * 3, Math.round(y / 3) * 3, a, b);
    draw.globalAlpha = 0.75;
    if (kind === 'bats') for (let i = 0; i < 8; i++) {
        const x = (time * (30 + i * 11 % 25) + i * 131) % (w + 60) - 30, y = height * (0.08 + i * 37 % 80 / 100) + Math.sin(time * 1.5 + i) * 18;
        draw.fillStyle = colours.bats[0];
        bat[Math.floor(time * 5 + i) % 2].forEach((line, row) => [...line].forEach((mark, column) => { if (mark === '#') square(x + column * 3, y + row * 3, 3, 3); }));
    } else for (let i = 0; i < 70; i++) {
        const y = (time * (18 + i * 7 % 23) + i * 97) % (height + 12) - 12, x = i * 61 % 100 / 100 * w + Math.sin(time * 0.6 + i) * 12, turned = Math.floor(time * 3 + i) % 2 === 0, side = i % 3 ? 3 : 6;
        draw.fillStyle = colours[kind][i % colours[kind].length];
        kind === 'snow' ? square(x, y, side, side) : square(x, y, turned ? 6 : 3, turned ? 3 : 6);
    }
}

let touched = Date.now(), walking = false;
async function walkBy() {
    if (walking || calm() || running() || document.hidden || Date.now() - touched < 20000) return;
    const rare = Math.random() < 1 / 66, ready = data.walkers.filter(w => w.game === game && !!w.rare === rare && have.has(`walk_${w.id}_0`));
    if (!ready.length) return;
    walking = true;
    const walker = pick(ready), frames = Array.from({ length: walker.frames }, (_, i) => `walk_${walker.id}_${i}`).filter(id => have.has(id)), toRight = Math.random() < 0.5, picture = h('img', { src: art(frames[0]), alt: '' }), began = Date.now();
    await picture.decode().catch(() => {});
    const side = picture.naturalWidth * 3;
    picture.style.width = side + 'px';
    if (toRight !== !!walker.right) picture.style.transform = 'scaleX(-1)';
    $('walk').append(picture);
    if (walker.clips) play(pick(walker.clips));
    let frame = -1;
    const step = () => {
        const time = (Date.now() - began) / 1000, way = time * walker.speed * 1.5 - side, now = Math.floor(time * 6) % frames.length;
        if (way > innerWidth) { picture.remove(); walking = false; touched = Date.now(); return; }
        if (now !== frame) picture.src = art(frames[frame = now]);
        picture.style.left = (toRight ? way : innerWidth - side - way) + 'px';
        setTimeout(step, 33);
    };
    step();
}

// ===[ Discord: what friends see ]===

let since = Math.floor(Date.now() / 1000), shown = '';
function presence() {
    const active = running(), last = state.games[active] && newest(active);
    const now = active ? { details: names[active], state: active === 'dojo' ? 'In a fight' : state.fans[active] ? 'A fan fight' : [last && whereabouts(last), last && `LV ${last.level}`].filter(Boolean).join(', ') || 'Just started' }
        : { details: 'In the menus', state: page === 'garden' ? `Visiting ${capital(flower)} in the garden` : page === 'wardrobe' ? 'Trying on hearts' : page === 'awards' ? 'Counting achievements' : page === 'phone' ? 'On the phone' : page === 'fans' ? 'Looking at the fan fights' : page === 'dojo' ? 'Choosing a fight in the dojo' : 'Deciding what to play' };
    if (now.details !== shown) { shown = now.details; since = Math.floor(Date.now() / 1000); }
    tell('presence', { ...now, start: since });
}

// ===[ Keys, a controller, and news from Program.cs ]===

function move(dx, dy) {
    const all = [...document.querySelectorAll('.item:not(:disabled)')], from = document.activeElement?.classList.contains('item') ? document.activeElement.getBoundingClientRect() : null;
    if (!from) return all[0]?.focus();
    let best = null, least = Infinity;
    for (const other of all) {
        if (other === document.activeElement) continue;
        const to = other.getBoundingClientRect(), x = to.left + to.width / 2 - from.left - from.width / 2, y = to.top + to.height / 2 - from.top - from.height / 2, ahead = x * dx + y * dy, aside = Math.abs(x * dy) + Math.abs(y * dx);
        if (ahead > 4 && (dx ? aside < Math.max(from.height, to.height) * 0.6 : true) && ahead + aside * 2 < least) { least = ahead + aside * 2; best = other; }
    }
    best?.focus();
}
function key(name) {
    touched = Date.now();
    if (!$('start').hidden) return true;
    const way = { ArrowUp: [0, -1], ArrowDown: [0, 1], ArrowLeft: [-1, 0], ArrowRight: [1, 0] }[name], range = document.activeElement?.querySelector?.('input[type=range]') || document.activeElement?.type === 'range' && document.activeElement;
    if (range && way?.[0]) { range.value = +range.value + way[0] * 5; range.dispatchEvent(new Event('input')); return true; }
    if (way) { move(...way); return true; }
    if (['z', 'Z', 'Enter', ' '].includes(name)) { const typed = document.activeElement?.querySelector?.('input[type=text]'); typed ? typed.focus() : document.activeElement?.click(); return true; }
    if (['x', 'X', 'Escape', 'Backspace'].includes(name)) { blip(1); back(); return true; }
}
addEventListener('keydown', event => {
    if (event.target.type === 'text') { if (event.key === 'Enter' || event.key === 'Escape') { event.preventDefault(); event.target.closest('.item').focus(); } return; }
    if (!event.ctrlKey && !event.altKey && key(event.key)) event.preventDefault();
});
addEventListener('pointerdown', () => { touched = Date.now(); audio.resume(); });
let over = null;
addEventListener('mousemove', event => { const now = event.target.closest?.('.item:not(:disabled)'); if (now && now !== over && document.activeElement?.type !== 'text') now.focus({ preventScroll: true }); over = now; });
addEventListener('focusin', event => { if (event.target.classList.contains('item') && event.relatedTarget?.isConnected) blip(0); });
document.addEventListener('contextmenu', event => event.preventDefault());

// A file dropped anywhere: the host looks what it is
const dropping = on => { if (takesZips() && !state.busy) { $('drop').textContent = 'Drop it here'; $('drop').hidden = !on; } };
for (const kind of ['dragenter', 'dragover']) addEventListener(kind, event => { event.preventDefault(); event.dataTransfer.dropEffect = takesZips() ? 'copy' : 'none'; dropping(true); });
addEventListener('dragleave', event => { if (!event.relatedTarget) dropping(false); });
addEventListener('drop', event => {
    event.preventDefault();
    dropping(false);
    const files = [...event.dataTransfer.files], view = window.chrome?.webview;
    if (!takesZips() || !files.length) return;
    if (view?.postMessageWithAdditionalObjects) view.postMessageWithAdditionalObjects({ command: 'add' }, files); else tell('add'); // an old WebView2: ask for it
});

const held = {};
function pad() {
    const pads = [...navigator.getGamepads?.() || []].filter(Boolean);
    if (!pads.length) return;
    const pressed = i => pads.some(one => one.buttons[i]?.pressed), tilted = (axis, way) => pads.some(one => one.axes[axis] * way > 0.5);
    const down = { ArrowUp: pressed(12) || tilted(1, -1), ArrowDown: pressed(13) || tilted(1, 1), ArrowLeft: pressed(14) || tilted(0, -1), ArrowRight: pressed(15) || tilted(0, 1), Enter: pressed(0), Escape: pressed(1) };
    // What is held while a game has the controller must be let go before it counts here
    const ours = !running() && document.hasFocus();
    for (const [name, is] of Object.entries(down)) { if (is && !held[name] && ours) key(name); held[name] = is; }
}

// A fan fight that is a page, over the menus
function showFight(address) {
    const frame = h('iframe', { id: 'fight', src: address, allow: 'gamepad; autoplay; fullscreen' });
    frame.onload = () => frame.focus();
    document.body.append(frame);
}
function endFight(error) { $('fight')?.remove(); tell('fanEnded', { error }); }
addEventListener('message', event => {
    const what = event.origin === 'https://fight.local' && event.data?.fight;
    if (what === 'started') $('fight')?.focus();
    else if (what) endFight(what === 'ended' ? '' : what);
});

function news(change) {
    if (change.fightPage) { showFight(change.fightPage); delete change.fightPage; }
    const wasRunning = running(), folders = JSON.stringify([state.games.undertale.folder, state.games.deltarune.folder, state.games.deltarune.chapters]);
    if (change.toast) { toast(change.toast); return; }
    if ('busy' in change) { state.busy = change.busy; $('drop').textContent = change.busy; $('drop').hidden = !change.busy; return; }
    Object.assign(state, change);
    if (change.restored) restored = true;
    if (change.dojoResult) fought(change.dojoResult);
    if (change.have) have = new Set(change.have);
    if (folders !== JSON.stringify([state.games.undertale.folder, state.games.deltarune.folder, state.games.deltarune.chapters])) extract();
    if (!page) set('visits', setting('visits.day', 0) === dayNumber() ? setting('visits', 0) + 1 : 1), set('visits.day', dayNumber());
    if (!page) { game = setting('last', 'undertale'); if (!state.games[game].folder) game = state.games.undertale.folder ? 'undertale' : 'deltarune'; open('chooser'); }
    else if (document.activeElement?.type !== 'text' && (change.games || change.have || change.saves && page === 'saves' || change.discord && page === 'settings' || change.fans || change.can || change.dojo)) { if (!(page === 'garden' && !change.have)) render(); }
    if (change.games) count();
    if (change.saves) check();
    if (wasRunning !== running()) { if (!running()) $('start').hidden = true; tune(); }
    if (change.games || change.saves || change.fans || change.dojo) presence();
}

(async () => {
    await Promise.all(['awards', 'hosts', 'walkers', 'phone', 'wardrobe', 'lines', 'areas', 'duets', 'moods', 'days', 'fights', 'battles'].map(async name => { const found = await fetch(`data/${name}.json`); data[name] = found.ok ? await found.json() : null; })); // battles: only with the dojo's program
    for (const fight of data.fights) names[fight.id] = fight.name;
    window.chrome?.webview?.addEventListener('message', event => news(event.data));
    setInterval(weather, 66);
    setInterval(pad, 33);
    setInterval(walkBy, 1000);
    setInterval(count, 15000);
    tell('ready');
})();

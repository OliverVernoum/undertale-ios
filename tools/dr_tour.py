#!/usr/bin/env python3
"""Visits every room of a DELTARUNE chapter through Engine/linux-harness and reports what went wrong.

    python3 -I tools/dr_tour.py <game folder> <chapter> <out folder> [--san] [--rooms a,b] [--per-run 20] [--frames 90]

The harness is built into <out>/../harness[-san] with a wrapper that times every frame, checks glGetError and
kills a frame that takes a minute. Writes <out>/report.json, report.txt and sheet_NN.png (needs Pillow).
Rooms are entered without their story state, so judge what looks odd by the game's code.
"""
import argparse, json, os, re, shutil, struct, subprocess, sys, tempfile

ENGINE = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'Engine')
TIMER = r'''
#include <stdio.h>
#include <time.h>
#include <unistd.h>
#include <GLES3/gl3.h>
int __real_bs_step_and_draw(int w, int h, float dt);
int __wrap_bs_step_and_draw(int w, int h, float dt) {
    static int frame;
    struct timespec a, b;
    alarm(60);
    clock_gettime(CLOCK_MONOTONIC, &a);
    int result = __real_bs_step_and_draw(w, h, dt);
    glFinish();
    clock_gettime(CLOCK_MONOTONIC, &b);
    printf("@@ %d %.1f %d %d\n", frame++, (b.tv_sec - a.tv_sec) * 1e3 + (b.tv_nsec - a.tv_nsec) / 1e6, (int) glGetError(), result);
    return result;
}
'''
SLOW_MS = 25


def rooms(data_win):
    with open(data_win, 'rb') as f:
        data = f.read()
    at = 8
    while at < len(data):
        name, size = data[at:at + 4], struct.unpack_from('<I', data, at + 4)[0]
        if name == b'ROOM':
            count = struct.unpack_from('<I', data, at + 8)[0]
            names = []
            for room in struct.unpack_from('<%dI' % count, data, at + 12):
                string = struct.unpack_from('<I', data, room)[0]
                names.append(data[string:string + struct.unpack_from('<I', data, string - 4)[0]].decode())
            return names
        at += 8 + size
    sys.exit(data_win + ': no ROOM chunk')


def start_keys(chapter):
    """Key presses from the chapter's title screen to a room where the player walks, and the frame the tour may begin."""
    def walk(at):  # Z, menu, down down, right to END of the name entry, confirm
        keys = [(at, 90), (at + 120, 90), (at + 220, 90), (at + 260, 40), (at + 275, 40)]
        keys += [(at + 290 + 12 * i, 39) for i in range(7)] + [(at + 390, 90), (at + 500, 39), (at + 530, 90)]
        return keys
    keys = walk(860 if chapter == 4 else 700)
    keys += [(keys[-1][0] + 30 * i, 90) for i in range(1, 31)]
    if chapter == 4:  # its name entry comes later, and the pressing above fills the name
        keys = walk(860) + [(1420 + 30 * i, 90) for i in range(40)]
        keys += [(2700, 40), (2715, 40)] + [(2730 + 12 * i, 39) for i in range(7)] + [(2830, 90), (2940, 39), (2970, 90)]
        return keys, 3100
    return keys, 2200


def build(where, san):
    out = os.path.join(where, 'harness-san' if san else 'harness')
    os.makedirs(out, exist_ok=True)
    timer_c, timer_o = os.path.join(out, 'timer.c'), os.path.join(out, 'timer.o')
    with open(timer_c, 'w') as f:
        f.write(TIMER)
    subprocess.run(['cc', '-O2', '-c', timer_c, '-o', timer_o], check=True)
    libs = timer_o + ' -Wl,--wrap=Runner_step -Wl,--wrap=bs_step_and_draw -lEGL -lGLESv2 -lm -lpthread -ldl'
    subprocess.run(['make', '-s', '-j2', '-C', os.path.join(ENGINE, 'linux-harness'), 'OUT=' + out, 'LDLIBS=' + libs]
                   + (['SAN=1'] if san else []), check=True, stdout=subprocess.DEVNULL)
    return os.path.join(out, 'harness')


def run(harness, game, chapter, names, frames, work, san):
    """One start of the game that visits names in turn. Returns (results per room entered, how it ended, log tail)."""
    keys, begin = start_keys(chapter)
    saves, shots = os.path.join(work, 'saves'), os.path.join(work, 'shots')
    shutil.rmtree(work, ignore_errors=True)
    os.makedirs(saves)
    os.makedirs(shots)
    total = begin + frames * len(names) + 1
    env = dict(os.environ, CHAPTER=str(chapter), MAPPED='1', BUDGET=str(400_000_000),
               POKE=','.join(f'{begin + i * frames}:room={n}' for i, n in enumerate(names)),
               PEEK=','.join(f'{begin + (i + 1) * frames - 1}:interact' for i in range(len(names))),
               ASAN_OPTIONS='detect_leaks=0', UBSAN_OPTIONS='print_stacktrace=1')
    command = [harness, 'run', os.path.join(game, 'data.win'), saves, shots, '640x480', str(total),
               ','.join(f'{f}:{k}:3' for f, k in keys),
               ','.join(str(begin + (i + 1) * frames - 1) for i in range(len(names)))]
    log_path = os.path.join(work, 'log')
    with open(log_path, 'wb') as log:
        try:
            code = subprocess.run(command, env=env, stdout=log, stderr=log, timeout=(120 + 5 * len(names)) * (6 if san else 1)).returncode
        except subprocess.TimeoutExpired:
            code = 'timeout'
    found, room, tail = {}, None, []
    with open(log_path, errors='replace') as log:
        for line in log:
            if line.startswith('@@ '):
                _, frame, ms, gl, _result = line.split()
                index = (int(frame) - begin) // frames
                room = names[index] if 0 <= index < len(names) else None
                if room:
                    r = found.setdefault(room, {'ms': [], 'gl': 0, 'messages': {}, 'ended_in': None, 'shot': None})
                    # the first frames load the room's textures
                    if (int(frame) - begin) % frames >= 3:
                        r['ms'].append(float(ms))
                    r['gl'] += gl != '0'
                continue
            tail = (tail + [line.rstrip()])[-40:]
            peek = re.match(r'frame (\d+) \(([^,]+),', line)
            if peek:
                index = (int(peek[1]) - begin) // frames
                if 0 <= index < len(names) and names[index] in found:
                    found[names[index]]['ended_in'] = peek[2]
            elif room and re.search(r'Unknown function|Stubbed|WARN|[Ee]rror|runtime error|AddressSanitizer', line):
                key = re.sub(r'\d+', 'N', line.strip())[:240]
                found[room]['messages'][key] = found[room]['messages'].get(key, 0) + 1
    for i, name in enumerate(names):
        shot = os.path.join(shots, 'c0_%05d.png' % (begin + (i + 1) * frames - 1))
        if name in found and os.path.exists(shot):
            found[name]['shot'] = shot
    return found, code, tail


def sheets(out, results, order):
    from PIL import Image, ImageDraw
    pictures = [n for n in order if results[n].get('shot')]
    for page in range(0, len(pictures), 30):
        sheet = Image.new('RGB', (1600, 6 * 256), (90, 0, 90))  # magenta gaps, so that a black room shows
        draw = ImageDraw.Draw(sheet)
        for i, name in enumerate(pictures[page:page + 30]):
            x, y = i % 5 * 320, i // 5 * 256
            sheet.paste(Image.open(results[name]['shot']).convert('RGB').resize((318, 238), Image.NEAREST), (x + 1, y + 16))
            draw.text((x + 2, y + 2), name, fill=(255, 255, 255))
        sheet.save(os.path.join(out, 'sheet_%02d.png' % (page // 30)))


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('game')
    p.add_argument('chapter', type=int, choices=range(1, 6))
    p.add_argument('out')
    p.add_argument('--san', action='store_true')
    p.add_argument('--rooms', help='only these, comma separated')
    p.add_argument('--per-run', type=int, default=20)
    p.add_argument('--frames', type=int, default=90)
    args = p.parse_args()
    out = os.path.abspath(args.out)
    os.makedirs(os.path.join(out, 'shots'), exist_ok=True)
    harness = build(os.path.dirname(out), args.san)
    every = rooms(os.path.join(args.game, 'chapter%d_windows' % args.chapter, 'data.win'))
    todo = args.rooms.split(',') if args.rooms else [n for n in every if not n.startswith(('PLACE_', 'ROOM_INITIALIZE'))]
    if set(todo) - set(every):
        sys.exit('no such room: %s' % ', '.join(sorted(set(todo) - set(every))))
    results, failures = {}, []
    work = tempfile.mkdtemp(prefix='dr_tour.')

    def keep(found):
        for name, r in found.items():
            if r['shot']:
                r['shot'] = shutil.copy(r['shot'], os.path.join(out, 'shots', name + '.png'))
            results[name] = r

    queue = list(todo)
    while queue:
        batch, queue = queue[:args.per_run], queue[args.per_run:]
        found, code, tail = run(harness, args.game, args.chapter, batch, args.frames, work, args.san)
        if code == 0:
            keep(found)
        else:
            entered = [n for n in batch if n in found]
            if not entered:
                sys.exit('the game failed before the first room (%s):\n%s' % (code, '\n'.join(tail)))
            bad = entered[-1]
            keep({n: r for n, r in found.items() if n != bad})
            # alone and fresh: was it the room, or what the rooms before it left behind?
            again, code2, tail2 = run(harness, args.game, args.chapter, [bad], args.frames, work, args.san)
            keep(again or {bad: found[bad]})
            failures.append({'room': bad, 'in_sequence': str(code), 'alone': str(code2), 'after': entered[:-1][-3:],
                             'tail': (tail2 if code2 else tail)[-25:]})
            queue = batch[batch.index(bad) + 1:] + queue
        print('%d/%d rooms, %d failures' % (len(results), len(todo), len(failures)), flush=True)
    shutil.rmtree(work)

    order = [n for n in todo if n in results]
    for name in order:
        ms = sorted(results[name].pop('ms'))
        results[name]['median_ms'] = ms[len(ms) // 2] if ms else 0
        results[name]['over'] = sum(m > SLOW_MS for m in ms)
    with open(os.path.join(out, 'report.json'), 'w') as f:
        json.dump({'rooms': results, 'failures': failures}, f, indent=1)
    messages = {}
    for name in order:
        for text, count in results[name]['messages'].items():
            messages.setdefault(text, []).append(name)
    with open(os.path.join(out, 'report.txt'), 'w') as f:
        f.write('chapter %d: %d of %d rooms visited, %d failures\n' % (args.chapter, len(order), len(todo), len(failures)))
        for x in failures:
            f.write('\nFAIL %(room)s: %(in_sequence)s in sequence, %(alone)s alone, after %(after)s\n' % x)
            f.write(''.join('    %s\n' % line for line in x['tail']))
        f.write('\nGL errors: %s\n' % [n for n in order if results[n]['gl']])
        f.write('\nmedian frame over %d ms:\n' % SLOW_MS)
        f.write(''.join('    %6.1f %s\n' % (results[n]['median_ms'], n) for n in order if results[n]['median_ms'] > SLOW_MS))
        f.write('\nmessages (rooms, first three):\n')
        for text, where in sorted(messages.items(), key=lambda m: -len(m[1])):
            f.write('    %d %s %s\n' % (len(where), where[:3], text))
    sheets(out, results, order)
    print(os.path.join(out, 'report.txt'))


if __name__ == '__main__':
    main()

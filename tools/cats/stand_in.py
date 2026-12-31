#!/usr/bin/env python3
"""stand_in.py folder: a fight without a game, for the tests of the apps. It is the real page with an "engine" that only writes down what works in the app it is in."""
import pathlib, sys
here, out = pathlib.Path(__file__).resolve().parent, pathlib.Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)
page = (here / 'shell.html').read_text().replace('$GODOT_HEAD_INCLUDE', '').replace('$GODOT_URL', 'index.js').replace('$GODOT_CONFIG', '{}')
(out / 'index.html').write_text(page)
(out / 'index.wasm').write_bytes(b'\0asm\1\0\0\0')
(out / 'index.pck').write_bytes(bytes(5_000_000))
(out / 'index.audio.worklet.js').write_text("registerProcessor('quiet', class extends AudioWorkletProcessor { process() { return true; } });")
(out / 'fight.txt').write_text('cats\n')
(out / 'index.js').write_text('''class Engine {
    async startGame() {
        const lines = [], tell = document.body.appendChild(document.createElement('pre')), pressed = [], context = new AudioContext();
        tell.style = 'position:fixed;inset:0;margin:0;color:#7f7;font:4vw monospace;background:#030';
        const good = async (name, work) => { try { lines.push((await work() ? 'yes ' : 'NO  ') + name); } catch (wrong) { lines.push('NO  ' + name + ': ' + wrong); } };
        await good('secure', () => isSecureContext);
        await good('wasm', () => WebAssembly.instantiateStreaming(fetch('index.wasm')));
        await good('files', async () => (await (await fetch('index.pck')).arrayBuffer()).byteLength === 5000000);
        await good('worklet', async () => { await context.audioWorklet.addModule('index.audio.worklet.js'); return new AudioWorkletNode(context, 'quiet'); });
        await good('WebGL 2', async () => {
            const gl = document.createElement('canvas').getContext('webgl2'), dot = new Uint8Array(4);
            await new Promise(done => setTimeout(done, 1000));
            gl.clearColor(1, 0, 0, 1); gl.clear(gl.COLOR_BUFFER_BIT); gl.readPixels(0, 0, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, dot);
            return !gl.isContextLost() && dot[0] === 255 && gl.getSupportedExtensions().length;
        });
        await good('saves', () => new Promise((yes, no) => { const ask = indexedDB.open('/userfs', 1); ask.onsuccess = () => yes(true); ask.onerror = no; }));
        document.getElementById('canvas').addEventListener('keydown', event => pressed.push(event.code));
        let pictures = 0;
        const draw = () => { pictures++; tell.textContent = [...lines, 'sound ' + context.state, 'pictures ' + pictures + ' in ' + (performance.now() / 1000).toFixed(1) + ' s', 'keys ' + pressed.slice(-4).join(' ')].join('\\n'); requestAnimationFrame(draw); };
        draw();
    }
}
''')

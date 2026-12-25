'use strict';
// The page is the one of the PC launcher. Here is what WebView2 gives it there, for the web view of a Mac.
window.chrome = { webview: Object.assign(new EventTarget(), { postMessage: message => webkit.messageHandlers.launcher.postMessage(JSON.stringify(message)) }) };
{
    // Songs reach the web view as waves (Files.swift). It goes by the ending of the name.
    const { get, set } = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'src');
    Object.defineProperty(HTMLMediaElement.prototype, 'src', { configurable: true, enumerable: true, get() { return get.call(this).replace(/\.ogg\.wav$/, '.ogg'); }, set(address) { set.call(this, String(address).replace(/\.ogg$/, '.ogg.wav')); } });
    // Cmd with a letter belongs to the menu bar: Cmd X is not the X that goes back
    addEventListener('keydown', event => { if (event.metaKey) event.stopImmediatePropagation(); }, true);
    addEventListener('DOMContentLoaded', () => {
        const style = document.createElement('style');
        style.textContent = `html { -webkit-user-select: none; cursor: default; } input { -webkit-user-select: text; }
            input[type=range] { -webkit-appearance: none; outline: none; height: 6px; background: var(--orange); } input[type=range]::-webkit-slider-thumb { -webkit-appearance: none; width: 14px; height: 22px; background: #fff; }`; // its own track is black on black
        document.head.append(style);
    });
}

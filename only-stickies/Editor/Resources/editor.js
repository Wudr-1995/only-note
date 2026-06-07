(function() {
    'use strict';

    const editor = document.body;
    let isSource = false;
    let rawMarkdown = '';
    let saveTimer = null;
    let isProgrammaticUpdate = false;

    console.log('[editor.js] loaded');

    // ----- Bridge: receive messages from Swift -----
    window.addEventListener('message', (e) => {
        const msg = typeof e.data === 'string' ? JSON.parse(e.data) : e.data;
        if (!msg || typeof msg !== 'object') return;

        switch (msg.type) {
            case 'setContent':
                isProgrammaticUpdate = true;
                rawMarkdown = msg.body || '';
                if (isSource) {
                    editor.textContent = rawMarkdown;
                } else {
                    editor.innerHTML = renderMarkdown(rawMarkdown);
                }
                isProgrammaticUpdate = false;
                break;
            case 'setSourceMode':
                isSource = !!msg.source;
                if (isSource) {
                    editor.textContent = rawMarkdown;
                    document.body.classList.add('source');
                } else {
                    editor.innerHTML = renderMarkdown(rawMarkdown);
                    document.body.classList.remove('source');
                }
                break;
            case 'focus':
                placeCaretAtStart(editor);
                break;
        }
    });

    function renderMarkdown(md) {
        let html;
        if (window.marked && window.marked.parse) {
            html = window.marked.parse(md);
        } else {
            html = md.replace(/[<>&]/g, c => ({'<':'&lt;','>':'&gt;','&':'&amp;'}[c]));
        }
        if (!html || html.trim() === '') {
            return '<p><br></p>';
        }
        return html;
    }

    function placeCaretAtStart(el) {
        el.focus();
        const range = document.createRange();
        const sel = window.getSelection();
        if (el.firstChild) {
            range.setStart(el.firstChild, 0);
        } else {
            range.setStart(el, 0);
        }
        range.collapse(true);
        sel.removeAllRanges();
        sel.addRange(range);
        console.log('[editor.js] caret placed, activeElement=', document.activeElement?.tagName);
    }

    function sendToSwift(payload) {
        if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.editor) {
            window.webkit.messageHandlers.editor.postMessage(payload);
        } else {
            console.log('[editor→swift]', JSON.stringify(payload));
        }
    }

    function onInput() {
        if (isProgrammaticUpdate) return;
        if (isSource) {
            rawMarkdown = editor.textContent;
        } else {
            rawMarkdown = editor.innerText;
        }
        sendToSwift({ type: 'contentChanged', body: rawMarkdown });
        if (saveTimer) clearTimeout(saveTimer);
    }
    editor.addEventListener('input', onInput);

    sendToSwift({ type: 'ready' });
})();

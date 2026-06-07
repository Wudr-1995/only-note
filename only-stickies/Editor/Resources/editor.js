(function() {
    'use strict';

    const editor = document.getElementById('editor');
    let isSource = false;
    let rawMarkdown = '';
    let saveTimer = null;
    let isProgrammaticUpdate = false;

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

    // Also handle native calls (window.webkit.messageHandlers.editor.postMessage)
    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.editor) {
        // We post back to Swift via the same handler, see send()
    }

    function renderMarkdown(md) {
        let html;
        if (window.marked && window.marked.parse) {
            html = window.marked.parse(md);
        } else {
            html = md.replace(/[<>&]/g, c => ({'<':'&lt;','>':'&gt;','&':'&amp;'}[c]));
        }
        // Empty contenteditable has no caret position. Inject a <p><br></p>
        // skeleton so the cursor has somewhere to land and the user can type
        // immediately after focus.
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
    }

    function sendToSwift(payload) {
        if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.editor) {
            window.webkit.messageHandlers.editor.postMessage(payload);
        } else {
            // Test fallback: log to console
            console.log('[editor→swift]', JSON.stringify(payload));
        }
    }

    // ----- User input → markdown → save -----
    function onInput() {
        if (isProgrammaticUpdate) return;
        if (isSource) {
            rawMarkdown = editor.textContent;
        } else {
            // In WYSIWYG mode we don't have a 1:1 roundtrip yet (v1 limitation).
            // Read the HTML back and store it as raw for now; v1 accepts this.
            rawMarkdown = editor.innerText;
        }
        sendToSwift({ type: 'contentChanged', body: rawMarkdown });
        if (saveTimer) clearTimeout(saveTimer);
    }
    editor.addEventListener('input', onInput);

    // Initial load: ask Swift for content
    sendToSwift({ type: 'ready' });
})();

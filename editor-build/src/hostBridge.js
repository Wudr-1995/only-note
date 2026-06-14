export function createHostBridge(options = {}) {
  const postMessage = typeof options.postMessage === 'function'
    ? options.postMessage
    : null;

  return {
    emit(type, payload = {}) {
      if (!postMessage) return;
      postMessage({ type, ...payload });
    },
  };
}

export function createWebKitHostBridge(win = window) {
  const handler = win.webkit?.messageHandlers?.editor;
  const postMessage = handler?.postMessage;
  return createHostBridge({
    postMessage: typeof postMessage === 'function'
      ? (message) => postMessage.call(handler, message)
      : null,
  });
}

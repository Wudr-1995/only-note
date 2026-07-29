import {
  insertLink,
  toggleBold,
  toggleFencedCode,
  toggleHeading,
  toggleInlineCode,
  toggleItalic,
  toggleOrderedList,
  toggleQuote,
  toggleUnorderedList,
} from './markdownCommands.js';

export const markdownKeymap = [
  { key: 'Mod-b', run: toggleBold },
  { key: 'Mod-Shift-b', run: toggleBold },
  { key: 'Mod-i', run: toggleItalic },
  { key: 'Mod-Shift-i', run: toggleItalic },
  { key: 'Mod-`', run: toggleInlineCode },
  { key: 'Mod-k', run: insertLink },
  { key: 'Mod-Shift-k', run: insertLink },
  { key: 'Mod-Alt-1', run: toggleHeading(1) },
  { key: 'Mod-Alt-2', run: toggleHeading(2) },
  { key: 'Mod-Alt-3', run: toggleHeading(3) },
  { key: 'Mod-Shift-.', run: toggleQuote },
  { key: 'Mod-Shift-8', run: toggleUnorderedList },
  { key: 'Mod-Shift-7', run: toggleOrderedList },
  { key: 'Mod-Shift-c', run: toggleFencedCode },
];

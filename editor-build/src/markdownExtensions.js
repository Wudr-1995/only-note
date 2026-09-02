import { TaskList } from '@lezer/markdown';

const STRIKETHROUGH_DELIMITER = { resolve: 'Strikethrough', mark: 'StrikethroughMark' };
const PUNCTUATION = /[!"#$%&'()*+,\-./:;<=>?@[\\\]^_`{|}~]/;

export const plainStrikethrough = {
  defineNodes: [
    { name: 'Strikethrough' },
    { name: 'StrikethroughMark' },
  ],
  parseInline: [{
    name: 'Strikethrough',
    parse(cx, next, pos) {
      if (next !== 126 || cx.char(pos + 1) !== 126 || cx.char(pos + 2) === 126) return -1;
      const before = cx.slice(pos - 1, pos);
      const after = cx.slice(pos + 2, pos + 3);
      const spaceBefore = /\s|^$/.test(before);
      const spaceAfter = /\s|^$/.test(after);
      const punctuationBefore = PUNCTUATION.test(before);
      const punctuationAfter = PUNCTUATION.test(after);
      return cx.addDelimiter(
        STRIKETHROUGH_DELIMITER,
        pos,
        pos + 2,
        !spaceAfter && (!punctuationAfter || spaceBefore || punctuationBefore),
        !spaceBefore && (!punctuationBefore || spaceAfter || punctuationAfter),
      );
    },
    after: 'Emphasis',
  }],
};

export const markdownExtensions = [
  TaskList,
  plainStrikethrough,
];

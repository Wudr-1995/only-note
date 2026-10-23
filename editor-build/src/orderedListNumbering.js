const ROMAN_VALUES = { i: 1, v: 5, x: 10, l: 50, c: 100, d: 500, m: 1000 };
const ROMAN_DIGITS = [
  [1000, 'm'], [900, 'cm'], [500, 'd'], [400, 'cd'],
  [100, 'c'], [90, 'xc'], [50, 'l'], [40, 'xl'],
  [10, 'x'], [9, 'ix'], [5, 'v'], [4, 'iv'], [1, 'i'],
];

export function nextOrderedValue(value, depth) {
  if (/^\d+$/.test(value)) return String(Number(value) + 1);
  const base = value.toLowerCase();
  if (depth % 3 === 2 && /^[ivxlcdm]+$/.test(base)) {
    let number = 1;
    for (let index = 0; index < base.length; index += 1) {
      const current = ROMAN_VALUES[base[index]];
      const next = ROMAN_VALUES[base[index + 1]] ?? 0;
      number += current < next ? -current : current;
    }
    let result = '';
    for (const [amount, digit] of ROMAN_DIGITS) {
      while (number >= amount) {
        result += digit;
        number -= amount;
      }
    }
    return result;
  }
  if (/^[a-z]+$/.test(base)) {
    const code = base.charCodeAt(base.length - 1);
    if (code < 122) return `${base.slice(0, -1)}${String.fromCharCode(code + 1)}`;
  }
  return value;
}

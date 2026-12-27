#!/usr/bin/env node

import crypto from 'node:crypto';
import fs from 'node:fs';
import fsp from 'node:fs/promises';
import path from 'node:path';
import vm from 'node:vm';

const VOID_ELEMENTS = new Set([
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input',
  'link', 'meta', 'param', 'source', 'track', 'wbr',
]);

const RAW_TEXT_ELEMENTS = new Set(['script', 'style']);

const NAMED_ENTITIES = {
  amp: '&',
  lt: '<',
  gt: '>',
  quot: '"',
  apos: "'",
  nbsp: '\u00a0',
};

function decodeHtmlEntities(input) {
  let out = '';
  let i = 0;
  while (i < input.length) {
    const amp = input.indexOf('&', i);
    if (amp === -1) {
      out += input.slice(i);
      break;
    }
    out += input.slice(i, amp);
    const semi = input.indexOf(';', amp + 1);
    if (semi === -1 || semi - amp > 12) {
      out += '&';
      i = amp + 1;
      continue;
    }
    const entity = input.slice(amp + 1, semi);
    if (entity.startsWith('#x') || entity.startsWith('#X')) {
      const code = Number.parseInt(entity.slice(2), 16);
      if (!Number.isNaN(code) && code >= 0 && code <= 0x10ffff) {
        out += String.fromCodePoint(code);
        i = semi + 1;
        continue;
      }
    } else if (entity.startsWith('#')) {
      const code = Number.parseInt(entity.slice(1), 10);
      if (!Number.isNaN(code) && code >= 0 && code <= 0x10ffff) {
        out += String.fromCodePoint(code);
        i = semi + 1;
        continue;
      }
    } else if (Object.hasOwn(NAMED_ENTITIES, entity)) {
      out += NAMED_ENTITIES[entity];
      i = semi + 1;
      continue;
    }
    out += '&';
    i = amp + 1;
  }
  return out;
}

function escapeHtmlAttr(value) {
  return String(value)
    .replaceAll('&', '&amp;')
    .replaceAll('"', '&quot;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');
}

function escapeHtmlText(value) {
  return String(value)
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');
}

function isWhitespaceChar(ch) {
  return ch === ' ' || ch === '\t' || ch === '\n' || ch === '\r' || ch === '\f';
}

function parseTagAttributes(rawAttrs) {
  const attrs = {};
  let i = 0;
  const len = rawAttrs.length;
  while (i < len) {
    while (i < len && (isWhitespaceChar(rawAttrs[i]) || rawAttrs[i] === '/')) {
      i++;
    }
    if (i >= len) break;

    const nameStart = i;
    while (
      i < len &&
      !isWhitespaceChar(rawAttrs[i]) &&
      rawAttrs[i] !== '=' &&
      rawAttrs[i] !== '/' &&
      rawAttrs[i] !== '>'
    ) {
      i++;
    }
    const name = rawAttrs.slice(nameStart, i).toLowerCase();
    if (!name) {
      i++;
      continue;
    }

    while (i < len && isWhitespaceChar(rawAttrs[i])) i++;
    let value = '';
    if (i < len && rawAttrs[i] === '=') {
      i++;
      while (i < len && isWhitespaceChar(rawAttrs[i])) i++;
      if (i < len && (rawAttrs[i] === '"' || rawAttrs[i] === "'")) {
        const quote = rawAttrs[i++];
        const valStart = i;
        while (i < len && rawAttrs[i] !== quote) i++;
        value = decodeHtmlEntities(rawAttrs.slice(valStart, i));
        if (i < len && rawAttrs[i] === quote) i++;
      } else {
        const valStart = i;
        while (i < len && !isWhitespaceChar(rawAttrs[i]) && rawAttrs[i] !== '>') {
          i++;
        }
        value = decodeHtmlEntities(rawAttrs.slice(valStart, i));
      }
    }
    attrs[name] = value;
  }
  return attrs;
}

function parseHtmlDocument(html) {
  const root = { type: 'root', tag: '#root', attrs: {}, children: [], parent: null };
  const stack = [root];
  const src = String(html ?? '');
  let i = 0;
  const len = src.length;

  const currentParent = () => stack[stack.length - 1];

  const pushText = (rawText) => {
    if (!rawText) return;
    currentParent().children.push({
      type: 'text',
      text: rawText,
      parent: currentParent(),
    });
  };

  while (i < len) {
    const parent = currentParent();
    if (parent.type === 'element' && RAW_TEXT_ELEMENTS.has(parent.tag)) {
      const closeToken = `</${parent.tag}`;
      const lowerSrc = src.toLowerCase();
      const closeIdx = lowerSrc.indexOf(closeToken, i);
      if (closeIdx === -1) {
        pushText(src.slice(i));
        break;
      }
      const gtIdx = src.indexOf('>', closeIdx + closeToken.length);
      if (gtIdx === -1) {
        pushText(src.slice(i));
        break;
      }
      pushText(src.slice(i, closeIdx));
      stack.pop();
      i = gtIdx + 1;
      continue;
    }

    const lt = src.indexOf('<', i);
    if (lt === -1) {
      pushText(decodeHtmlEntities(src.slice(i)));
      break;
    }
    if (lt > i) {
      pushText(decodeHtmlEntities(src.slice(i, lt)));
    }

    if (src.startsWith('<!--', lt)) {
      const endComment = src.indexOf('-->', lt + 4);
      i = endComment === -1 ? len : endComment + 3;
      continue;
    }

    if (src[lt + 1] === '!' || src[lt + 1] === '?') {
      const gt = src.indexOf('>', lt + 2);
      i = gt === -1 ? len : gt + 1;
      continue;
    }

    if (src[lt + 1] === '/') {
      const gt = src.indexOf('>', lt + 2);
      if (gt === -1) {
        i = len;
        break;
      }
      const closeTag = src.slice(lt + 2, gt).trim().toLowerCase();
      for (let s = stack.length - 1; s > 0; s--) {
        if (stack[s].tag === closeTag) {
          stack.length = s;
          break;
        }
      }
      i = gt + 1;
      continue;
    }

    // Find closing '>' of start tag respecting quoted attributes
    let cursor = lt + 1;
    let quote = null;
    while (cursor < len) {
      const ch = src[cursor];
      if (quote) {
        if (ch === quote) quote = null;
      } else if (ch === '"' || ch === "'") {
        quote = ch;
      } else if (ch === '>') {
        break;
      }
      cursor++;
    }
    if (cursor >= len) {
      pushText(decodeHtmlEntities(src.slice(lt)));
      break;
    }

    const inside = src.slice(lt + 1, cursor);
    let split = 0;
    while (
      split < inside.length &&
      !isWhitespaceChar(inside[split]) &&
      inside[split] !== '/'
    ) {
      split++;
    }
    const tag = inside.slice(0, split).toLowerCase();
    if (!tag) {
      pushText('<');
      i = lt + 1;
      continue;
    }

    const trimmedInside = inside.trimEnd();
    const selfClosing = trimmedInside.endsWith('/') || VOID_ELEMENTS.has(tag);
    const attrSlice = inside.slice(
      split,
      trimmedInside.endsWith('/') ? trimmedInside.length - 1 : inside.length,
    );
    const attrs = parseTagAttributes(attrSlice);

    const element = {
      type: 'element',
      tag,
      attrs,
      children: [],
      parent: currentParent(),
    };
    currentParent().children.push(element);
    if (!selfClosing) {
      stack.push(element);
    }
    i = cursor + 1;
  }

  return root;
}

function getElementText(node) {
  if (node.type === 'text') return node.text;
  let out = '';
  for (const child of node.children) {
    out += getElementText(child);
  }
  return out;
}

function serializeNode(node) {
  if (node.type === 'text') {
    return escapeHtmlText(node.text);
  }
  const attrStr = Object.entries(node.attrs)
    .map(([k, v]) => (v === '' ? ` ${k}=""` : ` ${k}="${escapeHtmlAttr(v)}"`))
    .join('');
  if (VOID_ELEMENTS.has(node.tag)) {
    return `<${node.tag}${attrStr}>`;
  }
  const inner = node.children.map(serializeNode).join('');
  return `<${node.tag}${attrStr}>${inner}</${node.tag}>`;
}

function serializeInnerHtml(node) {
  return node.children.map(serializeNode).join('');
}

function elementToBridgeMap(node) {
  return {
    text: getElementText(node),
    html: serializeInnerHtml(node),
    attrs: { ...node.attrs },
  };
}

function splitSelectorList(selector) {
  const parts = [];
  let start = 0;
  let bracketDepth = 0;
  let parenDepth = 0;
  let quote = null;

  for (let i = 0; i < selector.length; i++) {
    const ch = selector[i];
    if (quote) {
      if (ch === quote && selector[i - 1] !== '\\') quote = null;
      continue;
    }
    if (ch === '"' || ch === "'") {
      quote = ch;
    } else if (ch === '[') {
      bracketDepth++;
    } else if (ch === ']' && bracketDepth > 0) {
      bracketDepth--;
    } else if (ch === '(') {
      parenDepth++;
    } else if (ch === ')' && parenDepth > 0) {
      parenDepth--;
    } else if (ch === ',' && bracketDepth === 0 && parenDepth === 0) {
      const piece = selector.slice(start, i).trim();
      if (piece) parts.push(piece);
      start = i + 1;
    }
  }
  const tail = selector.slice(start).trim();
  if (tail) parts.push(tail);
  return parts;
}

function parseCompoundSelector(raw) {
  const compound = {
    tag: null,
    id: null,
    classes: [],
    attrs: [],
    pseudos: [],
  };
  let i = 0;
  const len = raw.length;

  while (i < len) {
    const ch = raw[i];
    if (ch === '#') {
      i++;
      const start = i;
      while (i < len && !'.#[]:'.includes(raw[i])) i++;
      compound.id = raw.slice(start, i);
    } else if (ch === '.') {
      i++;
      const start = i;
      while (i < len && !'.#[]:'.includes(raw[i])) i++;
      const cls = raw.slice(start, i);
      if (cls) compound.classes.push(cls);
    } else if (ch === '[') {
      i++;
      const end = raw.indexOf(']', i);
      const expr = (end === -1 ? raw.slice(i) : raw.slice(i, end)).trim();
      i = end === -1 ? len : end + 1;
      const opMatch = expr.match(/^([A-Za-z0-9_:-]+)\s*(?:(~=|\|=|\^=|\$=|\*=|=)\s*(.+))?$/);
      if (opMatch) {
        const attrName = opMatch[1].toLowerCase();
        const op = opMatch[2] || null;
        let val = opMatch[3] !== undefined ? opMatch[3].trim() : null;
        if (
          val !== null &&
          ((val.startsWith('"') && val.endsWith('"')) ||
            (val.startsWith("'") && val.endsWith("'")))
        ) {
          val = val.slice(1, -1);
        }
        compound.attrs.push({ name: attrName, op, value: val });
      }
    } else if (ch === ':') {
      i++;
      const start = i;
      while (i < len && !'.#['.includes(raw[i])) {
        if (raw[i] === '(') {
          const closeParen = raw.indexOf(')', i);
          i = closeParen === -1 ? len : closeParen + 1;
          break;
        }
        if (raw[i] === ':') break;
        i++;
      }
      compound.pseudos.push(raw.slice(start, i).toLowerCase());
    } else {
      const start = i;
      while (i < len && !'.#[]:'.includes(raw[i])) i++;
      const tag = raw.slice(start, i).toLowerCase();
      if (tag && tag !== '*') {
        compound.tag = tag;
      }
    }
  }
  return compound;
}

function parseComplexSelector(selector) {
  const tokens = [];
  let i = 0;
  const len = selector.length;

  while (i < len) {
    while (i < len && isWhitespaceChar(selector[i])) i++;
    if (i >= len) break;

    if (selector[i] === '>' || selector[i] === '+' || selector[i] === '~') {
      tokens.push({ type: 'combinator', value: selector[i] });
      i++;
      continue;
    }

    if (tokens.length > 0 && tokens[tokens.length - 1].type === 'compound') {
      tokens.push({ type: 'combinator', value: ' ' });
    }

    const start = i;
    let bracketDepth = 0;
    let parenDepth = 0;
    let quote = null;
    while (i < len) {
      const ch = selector[i];
      if (quote) {
        if (ch === quote && selector[i - 1] !== '\\') quote = null;
        i++;
        continue;
      }
      if (ch === '"' || ch === "'") {
        quote = ch;
      } else if (ch === '[') {
        bracketDepth++;
      } else if (ch === ']' && bracketDepth > 0) {
        bracketDepth--;
      } else if (ch === '(') {
        parenDepth++;
      } else if (ch === ')' && parenDepth > 0) {
        parenDepth--;
      } else if (
        bracketDepth === 0 &&
        parenDepth === 0 &&
        (isWhitespaceChar(ch) || ch === '>' || ch === '+' || ch === '~')
      ) {
        break;
      }
      i++;
    }
    tokens.push({
      type: 'compound',
      value: parseCompoundSelector(selector.slice(start, i)),
    });
  }

  return tokens;
}

function matchesCompound(node, compound) {
  if (node.type !== 'element') return false;
  if (compound.tag && node.tag !== compound.tag) return false;
  if (compound.id !== null && node.attrs.id !== compound.id) return false;

  if (compound.classes.length > 0) {
    const classSet = new Set(
      (node.attrs.class || '').split(/\s+/).filter(Boolean),
    );
    for (const cls of compound.classes) {
      if (!classSet.has(cls)) return false;
    }
  }

  for (const attr of compound.attrs) {
    if (!Object.hasOwn(node.attrs, attr.name)) return false;
    if (attr.op === null) continue;
    const actual = node.attrs[attr.name];
    const expected = attr.value ?? '';
    switch (attr.op) {
      case '=':
        if (actual !== expected) return false;
        break;
      case '~=':
        if (!actual.split(/\s+/).includes(expected)) return false;
        break;
      case '|=':
        if (actual !== expected && !actual.startsWith(`${expected}-`)) return false;
        break;
      case '^=':
        if (!expected || !actual.startsWith(expected)) return false;
        break;
      case '$=':
        if (!expected || !actual.endsWith(expected)) return false;
        break;
      case '*=':
        if (!expected || !actual.includes(expected)) return false;
        break;
      default:
        return false;
    }
  }

  if (compound.pseudos.length > 0) {
    const siblings = node.parent
      ? node.parent.children.filter((c) => c.type === 'element')
      : [node];
    const idx = siblings.indexOf(node);
    for (const pseudo of compound.pseudos) {
      if (pseudo === 'first-child' && idx !== 0) return false;
      if (pseudo === 'last-child' && idx !== siblings.length - 1) return false;
      if (pseudo.startsWith('nth-child(') && pseudo.endsWith(')')) {
        const arg = pseudo.slice('nth-child('.length, -1).trim();
        const n = Number.parseInt(arg, 10);
        if (Number.isNaN(n) || idx + 1 !== n) return false;
      }
    }
  }

  return true;
}

function matchesComplexTokens(node, tokens, tokenIndex) {
  const token = tokens[tokenIndex];
  if (!token || token.type !== 'compound') return false;
  if (!matchesCompound(node, token.value)) return false;
  if (tokenIndex === 0) return true;

  const comb = tokens[tokenIndex - 1];
  const prevIdx = tokenIndex - 2;
  if (!comb || comb.type !== 'combinator' || prevIdx < 0) return false;

  if (comb.value === '>') {
    return (
      node.parent !== null &&
      node.parent.type === 'element' &&
      matchesComplexTokens(node.parent, tokens, prevIdx)
    );
  }

  if (comb.value === ' ') {
    let anc = node.parent;
    while (anc && anc.type === 'element') {
      if (matchesComplexTokens(anc, tokens, prevIdx)) return true;
      anc = anc.parent;
    }
    return false;
  }

  if (comb.value === '+' || comb.value === '~') {
    if (!node.parent) return false;
    const elemSiblings = node.parent.children.filter((c) => c.type === 'element');
    const pos = elemSiblings.indexOf(node);
    if (comb.value === '+') {
      return pos > 0 && matchesComplexTokens(elemSiblings[pos - 1], tokens, prevIdx);
    }
    for (let s = pos - 1; s >= 0; s--) {
      if (matchesComplexTokens(elemSiblings[s], tokens, prevIdx)) return true;
    }
    return false;
  }

  return false;
}

function querySelectorAll(htmlContent, cssSelector) {
  const selectorList = splitSelectorList(String(cssSelector ?? ''));
  if (selectorList.length === 0) return [];

  const parsedSelectors = selectorList
    .map(parseComplexSelector)
    .filter((tokens) => tokens.length > 0);
  if (parsedSelectors.length === 0) return [];

  const root = parseHtmlDocument(htmlContent);
  const results = [];

  const walk = (node) => {
    for (const child of node.children) {
      if (child.type !== 'element') continue;
      const matched = parsedSelectors.some((tokens) =>
        matchesComplexTokens(child, tokens, tokens.length - 1),
      );
      if (matched) {
        results.push(elementToBridgeMap(child));
      }
      walk(child);
    }
  };

  walk(root);
  return results;
}

function querySelectorFirst(htmlContent, cssSelector) {
  const matches = querySelectorAll(htmlContent, cssSelector);
  return matches.length > 0 ? matches[0] : null;
}

function aesDecrypt(cipherTextBase64, keyStr, ivStr = '', mode = 'cbc') {
  const keyBuf = Buffer.from(String(keyStr ?? ''), 'utf8');
  const bits = keyBuf.length * 8;
  if (bits !== 128 && bits !== 192 && bits !== 256) {
    throw new Error(
      `AES key must be 16, 24, or 32 UTF-8 bytes (got ${keyBuf.length} bytes)`,
    );
  }

  const normalizedMode = String(mode ?? 'cbc').trim().toLowerCase();
  const modeMap = {
    cbc: `aes-${bits}-cbc`,
    ecb: `aes-${bits}-ecb`,
    ctr: `aes-${bits}-ctr`,
    sic: `aes-${bits}-ctr`,
    cfb64: `aes-${bits}-cfb`,
    ofb64: `aes-${bits}-ofb`,
    gcm: `aes-${bits}-gcm`,
  };
  const algorithm = modeMap[normalizedMode];
  if (!algorithm) {
    throw new Error(`Unsupported AES mode: ${mode}`);
  }

  const ivBuf =
    normalizedMode === 'ecb' ? null : Buffer.from(String(ivStr ?? ''), 'utf8');
  const cipherBuf = Buffer.from(String(cipherTextBase64 ?? ''), 'base64');

  if (normalizedMode === 'gcm') {
    if (cipherBuf.length < 16) {
      throw new Error('AES-GCM ciphertext too short to contain auth tag');
    }
    const authTag = cipherBuf.subarray(cipherBuf.length - 16);
    const encrypted = cipherBuf.subarray(0, cipherBuf.length - 16);
    const decipher = crypto.createDecipheriv(algorithm, keyBuf, ivBuf);
    decipher.setAuthTag(authTag);
    return Buffer.concat([decipher.update(encrypted), decipher.final()]).toString(
      'utf8',
    );
  }

  const decipher = crypto.createDecipheriv(algorithm, keyBuf, ivBuf);
  return Buffer.concat([decipher.update(cipherBuf), decipher.final()]).toString(
    'utf8',
  );
}

/**
 * Creates a `globalThis.Claw` Host Bridge mock matching `HostBridge` +
 * `JsPluginRuntime` in the Flutter app.
 */
export function createClawBridge({
  config = {},
  fetchImpl = globalThis.fetch,
  signal,
  onLog,
} = {}) {
  const logs = [];
  const httpTraces = [];

  const performHttp = async (method, url, body, headers) => {
    const start = Date.now();
    const targetUrl = String(url);
    const requestHeaders = {};
    if (headers && typeof headers === 'object') {
      for (const [k, v] of Object.entries(headers)) {
        if (v !== undefined && v !== null) {
          requestHeaders[String(k)] = String(v);
        }
      }
    }

    const init = {
      method,
      headers: requestHeaders,
      signal,
    };

    if (method === 'POST' && body !== undefined && body !== null) {
      if (
        typeof body === 'string' ||
        body instanceof Uint8Array ||
        Buffer.isBuffer(body)
      ) {
        init.body = body;
      } else {
        init.body = JSON.stringify(body);
        const hasContentType = Object.keys(requestHeaders).some(
          (k) => k.toLowerCase() === 'content-type',
        );
        if (!hasContentType) {
          requestHeaders['content-type'] = 'application/json';
        }
      }
    }

    try {
      const response = await fetchImpl(targetUrl, init);
      const bodyText = await response.text();
      const flatHeaders = {};
      response.headers.forEach((value, name) => {
        flatHeaders[name] = value;
      });
      httpTraces.push({
        method,
        url: targetUrl,
        statusCode: response.status,
        durationMs: Date.now() - start,
      });
      return {
        status: response.status,
        url: response.url || targetUrl,
        headers: flatHeaders,
        body: bodyText,
      };
    } catch (err) {
      httpTraces.push({
        method,
        url: targetUrl,
        statusCode: null,
        durationMs: Date.now() - start,
        error: err instanceof Error ? err.message : String(err),
      });
      throw err;
    }
  };

  const claw = {
    config: structuredClone(config ?? {}),
    http: {
      get: (url, headers) => performHttp('GET', url, undefined, headers),
      post: (url, body, headers) => performHttp('POST', url, body, headers),
    },
    html: {
      select: (html, cssSelector) => querySelectorAll(html, cssSelector),
      selectFirst: (html, cssSelector) => querySelectorFirst(html, cssSelector),
    },
    crypto: {
      md5: (str) =>
        crypto.createHash('md5').update(String(str ?? ''), 'utf8').digest('hex'),
      base64Encode: (str) =>
        Buffer.from(String(str ?? ''), 'utf8').toString('base64'),
      base64Decode: (str) =>
        Buffer.from(String(str ?? ''), 'base64').toString('utf8'),
      aesDecrypt: (cipherText, key, iv, mode) =>
        aesDecrypt(cipherText, key, iv, mode),
    },
    log: (level, message) => {
      const normalizedMsg =
        message === undefined
          ? 'undefined'
          : typeof message === 'string'
            ? message
            : JSON.stringify(message);
      const entry = {
        level: String(level),
        message: normalizedMsg,
        timestamp: new Date().toISOString(),
      };
      logs.push(entry);
      if (typeof onLog === 'function') {
        onLog(entry);
      }
    },
  };

  return { claw, logs, httpTraces };
}

export class SchemaValidationError extends Error {
  constructor(field, message) {
    super(`SchemaValidationException(${field}): ${message}`);
    this.name = 'SchemaValidationError';
    this.field = field;
    this.detail = message;
  }
}

function joinPath(prefix, field) {
  return prefix ? `${prefix}.${field}` : field;
}

function asJsonMap(value, fieldPath) {
  if (
    value !== null &&
    typeof value === 'object' &&
    !Array.isArray(value)
  ) {
    return value;
  }
  throw new SchemaValidationError(fieldPath, 'must be a JSON object');
}

function requireString(obj, key, { prefix = '', nonEmpty = false } = {}) {
  const fieldPath = joinPath(prefix, key);
  const value = obj[key];
  if (value === undefined || value === null) {
    throw new SchemaValidationError(fieldPath, 'is required');
  }
  if (typeof value !== 'string') {
    throw new SchemaValidationError(fieldPath, 'must be a String');
  }
  if (nonEmpty && value.trim().length === 0) {
    throw new SchemaValidationError(fieldPath, 'must be a non-empty String');
  }
  return value;
}

function optionalString(obj, key, { prefix = '' } = {}) {
  const value = obj[key];
  if (value === undefined || value === null) return null;
  if (typeof value !== 'string') {
    throw new SchemaValidationError(joinPath(prefix, key), 'must be a String');
  }
  return value;
}

function optionalNumber(obj, key, { prefix = '' } = {}) {
  const value = obj[key];
  if (value === undefined || value === null) return null;
  if (typeof value !== 'number' || !Number.isFinite(value)) {
    throw new SchemaValidationError(
      joinPath(prefix, key),
      'must be a finite num',
    );
  }
  return value;
}

function optionalBool(obj, key, { prefix = '', defaultValue = false } = {}) {
  const value = obj[key];
  if (value === undefined || value === null) return defaultValue;
  if (typeof value !== 'boolean') {
    throw new SchemaValidationError(joinPath(prefix, key), 'must be a bool');
  }
  return value;
}

function optionalStringMap(obj, key, { prefix = '' } = {}) {
  const value = obj[key];
  if (value === undefined || value === null) return {};
  const fieldPath = joinPath(prefix, key);
  if (typeof value !== 'object' || Array.isArray(value)) {
    throw new SchemaValidationError(fieldPath, 'must be a Map<String, String>');
  }
  for (const [k, v] of Object.entries(value)) {
    if (typeof v !== 'string') {
      throw new SchemaValidationError(
        `${fieldPath}.${k}`,
        'must have String key and String value',
      );
    }
  }
  return value;
}

function optionalStringList(obj, key, { prefix = '' } = {}) {
  const value = obj[key];
  if (value === undefined || value === null) return [];
  const fieldPath = joinPath(prefix, key);
  if (!Array.isArray(value)) {
    throw new SchemaValidationError(fieldPath, 'must be a List<String>');
  }
  for (let i = 0; i < value.length; i++) {
    if (typeof value[i] !== 'string') {
      throw new SchemaValidationError(`${fieldPath}[${i}]`, 'must be a String');
    }
  }
  return value;
}

function parseModelList(obj, key, parseFn, { prefix = '', required = true } = {}) {
  const fieldPath = joinPath(prefix, key);
  const value = obj[key];
  if (value === undefined || value === null) {
    if (required) {
      throw new SchemaValidationError(fieldPath, 'is required');
    }
    return [];
  }
  if (!Array.isArray(value)) {
    throw new SchemaValidationError(fieldPath, 'must be a List');
  }
  return value.map((item, i) => {
    const itemPrefix = `${fieldPath}[${i}]`;
    return parseFn(asJsonMap(item, itemPrefix), itemPrefix);
  });
}

function validateMediaItem(json, prefix) {
  requireString(json, 'id', { prefix });
  requireString(json, 'title', { prefix });
  optionalString(json, 'posterUrl', { prefix });
  optionalString(json, 'subtitle', { prefix });
  optionalString(json, 'type', { prefix });
  optionalNumber(json, 'rating', { prefix });
  optionalString(json, 'ratingSource', { prefix });
  optionalString(json, 'badge', { prefix });
}

function validateEpisode(json, prefix) {
  requireString(json, 'id', { prefix });
  requireString(json, 'name', { prefix });
}

function validateEpisodeServer(json, prefix) {
  requireString(json, 'name', { prefix });
  parseModelList(json, 'episodes', validateEpisode, { prefix });
}

function validateChapter(json, prefix) {
  requireString(json, 'id', { prefix });
  requireString(json, 'name', { prefix });
  optionalString(json, 'updatedAt', { prefix });
}

function validateSubtitleTrack(json, prefix) {
  requireString(json, 'url', { prefix });
  requireString(json, 'label', { prefix });
  optionalString(json, 'lang', { prefix });
}

function validateStreamSource(json, prefix) {
  requireString(json, 'url', { prefix, nonEmpty: true });
  optionalString(json, 'quality', { prefix });
  optionalStringMap(json, 'headers', { prefix });
  parseModelList(json, 'subtitles', validateSubtitleTrack, {
    prefix,
    required: false,
  });
}

function validateComicImage(json, prefix) {
  requireString(json, 'url', { prefix, nonEmpty: true });
  optionalStringMap(json, 'headers', { prefix });
}

function validateMediaCategory(json, prefix) {
  requireString(json, 'id', { prefix });
  requireString(json, 'name', { prefix });
}

function validateMediaSection(json, prefix) {
  requireString(json, 'id', { prefix });
  requireString(json, 'title', { prefix });
  optionalString(json, 'categoryId', { prefix });
  optionalString(json, 'layout', { prefix });
  parseModelList(json, 'items', validateMediaItem, { prefix });
}

function validateIptvChannel(json, prefix) {
  requireString(json, 'id', { prefix });
  requireString(json, 'name', { prefix });
  requireString(json, 'group', { prefix });
  optionalString(json, 'logoUrl', { prefix });
  requireString(json, 'streamUrl', { prefix, nonEmpty: true });
  optionalStringMap(json, 'headers', { prefix });
  optionalString(json, 'epgUrl', { prefix });
}

/**
 * Validates plugin output against the exact same rules as `lib/shared/models/media_models.dart`.
 * Returns the canonical model name or `null` if [functionName] has no mapped model.
 */
export function validateOutputSchema(functionName, data) {
  switch (functionName) {
    case 'getHome':
    case 'search': {
      const root = asJsonMap(data, 'root');
      parseModelList(root, 'items', validateMediaItem);
      optionalBool(root, 'hasNext', { defaultValue: false });
      return 'PagedMediaResult';
    }
    case 'getCategories': {
      if (Array.isArray(data)) {
        for (let i = 0; i < data.length; i++) {
          validateMediaCategory(
            asJsonMap(data[i], `categories[${i}]`),
            `categories[${i}]`,
          );
        }
        return 'MediaCategory[]';
      }
      const root = asJsonMap(data, 'root');
      parseModelList(root, 'categories', validateMediaCategory);
      return 'MediaCategory[]';
    }
    case 'getHomeSections': {
      if (data === null) {
        return 'MediaSection[]';
      }
      if (Array.isArray(data)) {
        for (let i = 0; i < data.length; i++) {
          validateMediaSection(
            asJsonMap(data[i], `sections[${i}]`),
            `sections[${i}]`,
          );
        }
        return 'MediaSection[]';
      }
      const root = asJsonMap(data, 'root');
      parseModelList(root, 'sections', validateMediaSection);
      return 'MediaSection[]';
    }
    case 'getDetail': {
      const root = asJsonMap(data, 'root');
      requireString(root, 'id');
      requireString(root, 'title');
      optionalString(root, 'posterUrl');
      optionalString(root, 'author');
      optionalString(root, 'description');
      optionalStringList(root, 'tags');
      parseModelList(root, 'servers', validateEpisodeServer, { required: false });
      parseModelList(root, 'chapters', validateChapter, { required: false });
      parseModelList(
        root,
        'downloadLinks',
        (item, prefix) => {
          requireString(item, 'label', { prefix });
          requireString(item, 'url', { prefix });
        },
        { required: false },
      );
      optionalNumber(root, 'rating');
      optionalString(root, 'ratingSource');
      return 'MediaDetail';
    }
    case 'getStream': {
      const root = asJsonMap(data, 'root');
      const streams = parseModelList(root, 'streams', validateStreamSource);
      if (streams.length === 0) {
        throw new SchemaValidationError('streams', 'must contain at least one stream');
      }
      return 'StreamResult';
    }
    case 'getChapter': {
      const root = asJsonMap(data, 'root');
      const type = requireString(root, 'type');
      if (type !== 'comic' && type !== 'novel') {
        throw new SchemaValidationError(
          'type',
          `must be "comic" or "novel", got "${type}"`,
        );
      }
      const images = parseModelList(root, 'images', validateComicImage, {
        required: false,
      });
      const content = optionalString(root, 'content');
      optionalBool(root, 'isHtml', { defaultValue: false });

      if (type === 'comic' && images.length === 0) {
        throw new SchemaValidationError(
          'images',
          'comic chapter must contain at least one image',
        );
      }
      if (type === 'novel' && content === null) {
        throw new SchemaValidationError(
          'content',
          'novel chapter must contain non-null content',
        );
      }
      return 'ChapterContent';
    }
    case 'getChannels': {
      if (Array.isArray(data)) {
        for (let i = 0; i < data.length; i++) {
          validateIptvChannel(
            asJsonMap(data[i], `channels[${i}]`),
            `channels[${i}]`,
          );
        }
        return 'IptvChannel[]';
      }
      const root = asJsonMap(data, 'root');
      parseModelList(root, 'channels', validateIptvChannel);
      return 'IptvChannel[]';
    }
    default:
      return null;
  }
}

function resolveTimeoutMs(config, explicitTimeoutMs) {
  if (typeof explicitTimeoutMs === 'number' && explicitTimeoutMs > 0) {
    return explicitTimeoutMs;
  }
  if (config && typeof config.timeoutMs === 'number' && config.timeoutMs > 0) {
    return config.timeoutMs;
  }
  if (
    config &&
    typeof config.timeoutSeconds === 'number' &&
    config.timeoutSeconds > 0
  ) {
    return config.timeoutSeconds * 1000;
  }
  return 15000;
}

/**
 * Loads a CommonJS plugin in an isolated `vm` context with `globalThis.Claw`,
 * invokes `functionName(...args)` with timeout, and validates output schema.
 */
export async function runPlugin({
  pluginPath,
  functionName,
  args = [],
  config = {},
  timeoutMs,
  fetchImpl = globalThis.fetch,
  onLog,
}) {
  const resolvedPath = path.resolve(pluginPath);
  const script = await fsp.readFile(resolvedPath, 'utf8');
  const effectiveTimeoutMs = resolveTimeoutMs(config, timeoutMs);
  const controller = new AbortController();

  const { claw, logs, httpTraces } = createClawBridge({
    config,
    fetchImpl,
    signal: controller.signal,
    onLog,
  });

  const moduleObj = { exports: {} };
  const sandbox = {
    module: moduleObj,
    exports: moduleObj.exports,
    Claw: claw,
    URL,
    URLSearchParams,
    TextEncoder,
    TextDecoder,
    setTimeout,
    clearTimeout,
    console: {
      log: (...parts) => claw.log('info', parts.map(String).join(' ')),
      info: (...parts) => claw.log('info', parts.map(String).join(' ')),
      warn: (...parts) => claw.log('warn', parts.map(String).join(' ')),
      error: (...parts) => claw.log('error', parts.map(String).join(' ')),
    },
  };
  sandbox.globalThis = sandbox;

  const start = Date.now();
  const context = vm.createContext(sandbox);

  let timer;
  try {
    vm.runInContext(script, context, {
      filename: resolvedPath,
      timeout: effectiveTimeoutMs,
    });

    const exported =
      (sandbox.module && sandbox.module.exports) || sandbox.exports || {};
    const targetFn = exported[functionName];
    if (typeof targetFn !== 'function') {
      throw new Error(`Plugin function "${functionName}" is not exported.`);
    }

    const invocationPromise = Promise.resolve().then(() =>
      targetFn.apply(exported, args),
    );

    const timeoutPromise = new Promise((_, reject) => {
      timer = setTimeout(() => {
        controller.abort();
        reject(
          new Error(
            `Plugin function "${functionName}" timed out after ${effectiveTimeoutMs}ms`,
          ),
        );
      }, effectiveTimeoutMs);
    });

    const rawResult = await Promise.race([invocationPromise, timeoutPromise]);
    const data = JSON.parse(
      JSON.stringify(rawResult === undefined ? null : rawResult),
    );
    const modelName = validateOutputSchema(functionName, data);

    return {
      ok: true,
      modelName,
      data,
      logs,
      httpTraces,
      durationMs: Date.now() - start,
    };
  } finally {
    if (timer !== undefined) {
      clearTimeout(timer);
    }
    controller.abort();
  }
}

function parseCliArgValue(raw) {
  if (raw === 'true') return true;
  if (raw === 'false') return false;
  if (raw === 'null') return null;
  if (/^-?\d+(?:\.\d+)?$/.test(raw)) {
    const num = Number(raw);
    if (Number.isFinite(num)) return num;
  }
  if (
    (raw.startsWith('{') && raw.endsWith('}')) ||
    (raw.startsWith('[') && raw.endsWith(']'))
  ) {
    try {
      return JSON.parse(raw);
    } catch {
      return raw;
    }
  }
  return raw;
}

function parseCliArgs(argv) {
  const positional = [];
  let configPath = null;
  let timeoutMs;
  let help = false;

  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === '--help' || arg === '-h') {
      help = true;
    } else if (arg === '--config') {
      if (i + 1 >= argv.length) {
        throw new Error('--config requires a file path');
      }
      configPath = argv[++i];
    } else if (arg.startsWith('--config=')) {
      configPath = arg.slice('--config='.length);
    } else if (arg === '--timeout') {
      if (i + 1 >= argv.length) {
        throw new Error('--timeout requires milliseconds');
      }
      timeoutMs = Number.parseInt(argv[++i], 10);
    } else if (arg.startsWith('--timeout=')) {
      timeoutMs = Number.parseInt(arg.slice('--timeout='.length), 10);
    } else {
      positional.push(arg);
    }
  }

  return { positional, configPath, timeoutMs, help };
}

function printUsage() {
  console.error(
    'Usage: node devtools/cli/claw-test.mjs <plugin.js> <functionName> [args...] [--config path/to/config.json] [--timeout ms]',
  );
}

async function main() {
  const { positional, configPath, timeoutMs, help } = parseCliArgs(
    process.argv.slice(2),
  );
  if (help || positional.length < 2) {
    printUsage();
    process.exit(help ? 0 : 1);
  }

  const [pluginPath, functionName, ...rawFnArgs] = positional;
  const fnArgs = rawFnArgs.map(parseCliArgValue);

  let config = {};
  if (configPath) {
    const rawConfig = await fsp.readFile(path.resolve(configPath), 'utf8');
    config = JSON.parse(rawConfig);
  }

  const result = await runPlugin({
    pluginPath,
    functionName,
    args: fnArgs,
    config,
    timeoutMs,
    onLog: (entry) => {
      console.error(`[Claw.log][${entry.level}] ${entry.message}`);
    },
  });

  const statusLabel = result.modelName
    ? `[PASS] Schema valid (${result.modelName}) - ${result.durationMs}ms`
    : `[PASS] Executed ${functionName} (no mapped schema) - ${result.durationMs}ms`;
  console.log(statusLabel);
  console.log(JSON.stringify(result.data, null, 2));
}

const isEntrypoint = (() => {
  if (!process.argv[1]) return false;
  try {
    return (
      fs.realpathSync(process.argv[1]) ===
      fs.realpathSync(new URL(import.meta.url))
    );
  } catch {
    return false;
  }
})();

if (isEntrypoint) {
  main().catch((err) => {
    console.error(`[FAIL] ${err instanceof Error ? err.message : String(err)}`);
    process.exit(1);
  });
}

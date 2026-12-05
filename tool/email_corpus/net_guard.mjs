// Match lib/src/images/network_address.dart and HtmlTrackerHeuristics.
import { lookup as resolveDns } from 'node:dns/promises';
import http from 'node:http';
import https from 'node:https';
import { isIP } from 'node:net';

const unbracket = (host) => host.replace(/^\[|\]$/g, '');

function nonPublicV4(a, b, c) {
  return a === 0 || a === 10 || a === 127 || a >= 224 ||
    (a === 100 && b >= 64 && b <= 127) ||
    (a === 169 && b === 254) ||
    (a === 172 && b >= 16 && b <= 31) ||
    (a === 192 && (b === 168 || (b === 0 && c === 0))) ||
    (a === 198 && (b === 18 || b === 19));
}

export function isNonPublicAddress(ip) {
  const address = unbracket(ip);
  const family = isIP(address);
  if (family === 4) return nonPublicV4(...address.split('.').map(Number));
  if (family !== 6 || address.includes('%')) return true;

  // The URL parser canonicalizes dotted IPv4 tails before expanding the words.
  const canonical = unbracket(new URL('http://[' + address + ']').hostname);
  const [head, tail] = canonical.split('::');
  const left = head ? head.split(':') : [];
  const right = tail ? tail.split(':') : [];
  const words = [
    ...left,
    ...Array(8 - left.length - right.length).fill('0'),
    ...right,
  ].map((word) => Number.parseInt(word, 16));
  const [first, second, third, fourth, fifth, sixth, seventh, eighth] = words;
  if ((first & 0xfe00) === 0xfc00 ||
      (first & 0xffc0) === 0xfe80 ||
      (first & 0xffc0) === 0xfec0 ||
      (first & 0xff00) === 0xff00) return true;
  const embedded = (first === 0 && second === 0 && third === 0 &&
      fourth === 0 && fifth === 0 && (sixth === 0 || sixth === 0xffff)) ||
    (first === 0x64 && second === 0xff9b && third === 0 &&
      fourth === 0 && fifth === 0 && sixth === 0);
  return embedded && nonPublicV4(seventh >> 8, seventh & 255, eighth >> 8);
}

export function isLocalHostName(host) {
  const name = host.toLowerCase().replace(/\.+$/, '');
  return ['localhost', 'local', 'home.arpa', 'internal'].some(
    (suffix) => name === suffix || name.endsWith('.' + suffix),
  );
}

// Fetch Standard, https://fetch.spec.whatwg.org/#port-blocking.
const badPorts = new Set([
  0, 1, 7, 9, 11, 13, 15, 17, 19, 20, 21, 22, 23, 25, 37, 42, 43, 53,
  69, 77, 79, 87, 95, 101, 102, 103, 104, 109, 110, 111, 113, 115, 117,
  119, 123, 135, 137, 139, 143, 161, 179, 389, 427, 465, 512, 513, 514,
  515, 526, 530, 531, 532, 540, 548, 554, 556, 563, 587, 601, 636, 989,
  990, 993, 995, 1719, 1720, 1723, 2049, 3659, 4045, 4190, 5060, 5061,
  6000, 6566, 6665, 6666, 6667, 6668, 6669, 6679, 6697, 10080,
]);

export function hasBadPort(url) {
  return url.port !== '' && badPorts.has(Number(url.port));
}

export function isTrackerSize(width, height) {
  const declared = [width, height].filter((side) => side != null);
  return declared.length > 0 && declared.every((side) => side <= 2);
}

function requestImage(url, address, signal) {
  const transport = url.protocol === 'https:' ? https : http;
  return new Promise((resolve, reject) => {
    const request = transport.get(url, {
      agent: false,
      signal,
      lookup: (_host, options, callback) => {
        if (options.all) callback(null, [address]);
        else callback(null, address.address, address.family);
      },
      headers: { 'User-Agent': 'Mozilla/5.0', Accept: 'image/*' },
    }, resolve);
    request.once('error', reject);
  });
}

const redirects = new Set([301, 302, 303, 307, 308]);

export async function fetchPublicImage(
  input,
  { maxBytes, timeoutMs, maxRedirects = 5, lookup = resolveDns },
) {
  if (!Number.isSafeInteger(maxBytes) || maxBytes < 1 ||
      !Number.isSafeInteger(timeoutMs) || timeoutMs < 1 ||
      !Number.isSafeInteger(maxRedirects) || maxRedirects < 0) {
    throw new RangeError('Invalid image fetch limits');
  }
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  const { signal } = controller;
  const timedOut = new Promise((_, reject) => {
    signal.addEventListener('abort', () => reject(signal.reason), { once: true });
  });
  try {
    let url = new URL(input);
    for (let hop = 0; ; hop++) {
      if ((url.protocol !== 'http:' && url.protocol !== 'https:') ||
          url.username || url.password) return { status: 'blocked-url' };
      if (hasBadPort(url)) return { status: 'blocked-port' };
      const host = unbracket(url.hostname);
      if (isLocalHostName(host)) return { status: 'blocked-private' };
      const literal = isIP(host);
      const addresses = literal ? [{ address: host, family: literal }] :
        await Promise.race([lookup(host, { all: true, verbatim: true }), timedOut]);
      if (!addresses.length || addresses.some(({ address }) => isNonPublicAddress(address))) {
        return { status: 'blocked-private' };
      }
      const response = await requestImage(url, addresses[0], signal);
      const status = response.statusCode;
      if (redirects.has(status)) {
        const location = response.headers.location;
        response.destroy();
        if (!location || hop === maxRedirects) return { status: 'blocked-redirect' };
        url = new URL(location, url);
        continue;
      }
      if (status !== 200) {
        response.destroy();
        return { status };
      }
      if (Number(response.headers['content-length']) > maxBytes) {
        response.destroy();
        return { status: 'too-large' };
      }
      const chunks = [];
      let bytes = 0;
      for await (const chunk of response) {
        bytes += chunk.length;
        if (bytes > maxBytes) {
          response.destroy();
          return { status: 'too-large' };
        }
        chunks.push(chunk);
      }
      return {
        status,
        type: response.headers['content-type'] ?? '',
        bytes,
        body: Buffer.concat(chunks, bytes),
      };
    }
  } catch (error) {
    return { status: 'error', error: String(error.code ?? error.name), retry: true };
  } finally {
    clearTimeout(timer);
  }
}

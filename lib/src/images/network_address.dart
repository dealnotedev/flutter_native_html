import '../parsing/url_normalizer.dart';

/// Network address checks shared by the remote image policy (literal hosts,
/// before any I/O) and the native transport (resolved addresses, redirects).
///
/// The ranges follow Chrome's Private Network Access: a message must not make
/// the device reach its loopback interface, the local network or link-local
/// services (for example a cloud metadata endpoint at 169.254.169.254).

/// Ports on the Fetch standard's "bad port" list, which browsers never
/// connect to (https://fetch.spec.whatwg.org/#port-blocking).
const Set<int> htmlBadPorts = {
  0, 1, 7, 9, 11, 13, 15, 17, 19, 20, 21, 22, 23, 25, 37, 42, 43, 53, 69, //
  77, 79, 87, 95, 101, 102, 103, 104, 109, 110, 111, 113, 115, 117, 119, //
  123, 135, 137, 139, 143, 161, 179, 389, 427, 465, 512, 513, 514, 515, //
  526, 530, 531, 532, 540, 548, 554, 556, 563, 587, 601, 636, 989, 990, //
  993, 995, 1719, 1720, 1723, 2049, 3659, 4045, 4190, 5060, 5061, 6000, //
  6566, 6665, 6666, 6667, 6668, 6669, 6679, 6697, 10080,
};

/// Whether [uri] names an explicit port on the bad-port list.
bool htmlHasBadPort(Uri uri) => uri.hasPort && htmlBadPorts.contains(uri.port);

/// [host] normalized for comparison: lower case, punycode, without a
/// trailing dot or IPv6 brackets.
String htmlNormalizeHost(String host) {
  var value = host.trim();
  if (value.startsWith('[') && value.endsWith(']')) {
    value = value.substring(1, value.length - 1);
  }
  value = HtmlNormalizedUrl.hostToAscii(value);
  while (value.endsWith('.')) {
    value = value.substring(0, value.length - 1);
  }
  return value;
}

/// A host pattern of an allow or block list, normalized like a host.
/// `example.com`, `.example.com` and `*.example.com` all become
/// `example.com`, which matches the host and its subdomains.
String htmlNormalizeHostPattern(String pattern) {
  var value = pattern.trim();
  if (value.startsWith('*.')) value = value.substring(2);
  while (value.startsWith('.')) {
    value = value.substring(1);
  }
  // A pattern written as a URL or with a port: keep the host.
  final scheme = value.indexOf('://');
  if (scheme >= 0) value = value.substring(scheme + 3);
  final slash = value.indexOf('/');
  if (slash >= 0) value = value.substring(0, slash);
  if (!value.startsWith('[')) {
    final colon = value.lastIndexOf(':');
    if (colon >= 0 && value.indexOf(':') == colon) {
      value = value.substring(0, colon);
    }
  } else {
    final end = value.indexOf(']');
    if (end > 0) value = value.substring(0, end + 1);
  }
  return htmlNormalizeHost(value);
}

/// Whether the normalized [host] matches one of [patterns] (raw patterns,
/// normalized here). Names match the pattern and its subdomains; IP
/// literals match exactly.
bool htmlHostMatches(String host, Iterable<String> patterns) {
  final normalized = htmlNormalizeHost(host);
  final literal = htmlIpLiteral(normalized) != null;
  for (final raw in patterns) {
    final pattern = htmlNormalizeHostPattern(raw);
    if (pattern.isEmpty) continue;
    if (normalized == pattern) return true;
    if (literal || htmlIpLiteral(pattern) != null) continue;
    if (normalized.endsWith('.$pattern')) return true;
  }
  return false;
}

/// The bytes of an IP literal host (4 for IPv4, 16 for IPv6), or null for a
/// name. IPv4 is parsed like the WHATWG URL parser does, so decimal
/// (`2130706433`), octal (`0177.0.0.1`), hex (`0x7f.1`) and shortened forms
/// are recognised.
List<int>? htmlIpLiteral(String host) {
  var value = host;
  if (value.startsWith('[') && value.endsWith(']')) {
    value = value.substring(1, value.length - 1);
  }
  if (value.contains(':')) {
    try {
      return Uri.parseIPv6Address(value.split('%').first);
    } on FormatException {
      return null;
    }
  }
  return _parseIpv4(value);
}

List<int>? _parseIpv4(String host) {
  if (host.isEmpty) return null;
  var parts = host.split('.');
  if (parts.last.isEmpty && parts.length > 1) {
    parts = parts.sublist(0, parts.length - 1);
  }
  if (parts.length > 4) return null;
  final numbers = <int>[];
  for (final part in parts) {
    final number = _ipv4Number(part);
    if (number == null) return null;
    numbers.add(number);
  }
  for (var i = 0; i < numbers.length - 1; i++) {
    if (numbers[i] > 255) return null;
  }
  final last = numbers.last;
  final lastBytes = 5 - numbers.length;
  if (last >= _pow256(lastBytes)) return null;
  final bytes = <int>[...numbers.sublist(0, numbers.length - 1)];
  for (var i = lastBytes - 1; i >= 0; i--) {
    bytes.add((last ~/ _pow256(i)) % 256);
  }
  return bytes;
}

int _pow256(int exponent) {
  var value = 1;
  for (var i = 0; i < exponent; i++) {
    value *= 256;
  }
  return value;
}

int? _ipv4Number(String part) {
  if (part.isEmpty) return null;
  var text = part.toLowerCase();
  var radix = 10;
  if (text.length >= 2 && text.startsWith('0x')) {
    text = text.substring(2);
    radix = 16;
    if (text.isEmpty) return 0;
  } else if (text.length >= 2 && text.startsWith('0')) {
    text = text.substring(1);
    radix = 8;
  }
  final valid = switch (radix) {
    16 => RegExp(r'^[0-9a-f]+$'),
    8 => RegExp(r'^[0-7]+$'),
    _ => RegExp(r'^[0-9]+$'),
  };
  if (!valid.hasMatch(text) || text.length > 12) return null;
  return int.parse(text, radix: radix);
}

/// Whether [address] (4 or 16 bytes) is not a public unicast address:
/// unspecified, loopback, private, carrier-grade NAT, link-local,
/// multicast, reserved or broadcast. IPv4 embedded in IPv4-mapped,
/// IPv4-compatible and NAT64 (`64:ff9b::/96`) IPv6 addresses is checked
/// as IPv4.
bool htmlIsNonPublicAddress(List<int> address) {
  if (address.length == 4) return _nonPublicIpv4(address);
  if (address.length != 16) return true;
  final allZeroPrefix = address.sublist(0, 10).every((b) => b == 0);
  // ::ffff:a.b.c.d (mapped) and ::a.b.c.d (compatible, deprecated).
  if (allZeroPrefix &&
      ((address[10] == 0xff && address[11] == 0xff) ||
          (address[10] == 0 && address[11] == 0))) {
    final v4 = address.sublist(12);
    if (address[10] == 0 && v4.every((b) => b == 0)) return true; // ::
    if (address[10] == 0 &&
        v4[0] == 0 &&
        v4[1] == 0 &&
        v4[2] == 0 &&
        v4[3] == 1) {
      return true; // ::1
    }
    return _nonPublicIpv4(v4);
  }
  // NAT64 well-known prefix 64:ff9b::/96.
  if (address[0] == 0x00 &&
      address[1] == 0x64 &&
      address[2] == 0xff &&
      address[3] == 0x9b &&
      address.sublist(4, 12).every((b) => b == 0)) {
    return _nonPublicIpv4(address.sublist(12));
  }
  final first = address[0];
  if ((first & 0xfe) == 0xfc) return true; // fc00::/7 unique local
  if (first == 0xfe && (address[1] & 0xc0) == 0x80) return true; // fe80::/10
  if (first == 0xfe && (address[1] & 0xc0) == 0xc0) return true; // fec0::/10
  if (first == 0xff) return true; // multicast
  return false;
}

bool _nonPublicIpv4(List<int> a) {
  final b0 = a[0];
  final b1 = a[1];
  if (b0 == 0) return true; // 0.0.0.0/8
  if (b0 == 10) return true; // 10/8
  if (b0 == 127) return true; // loopback
  if (b0 == 100 && (b1 & 0xc0) == 64) return true; // 100.64/10 CGNAT
  if (b0 == 169 && b1 == 254) return true; // link-local
  if (b0 == 172 && (b1 & 0xf0) == 16) return true; // 172.16/12
  if (b0 == 192 && b1 == 168) return true; // 192.168/16
  if (b0 == 192 && b1 == 0 && a[2] == 0) return true; // 192.0.0/24
  if (b0 == 198 && (b1 & 0xfe) == 18) return true; // 198.18/15 benchmark
  if (b0 >= 224) return true; // multicast, reserved, broadcast
  return false;
}

/// Whether [host] (normalized) is a name reserved for the local machine or
/// network, including single-label names and private DNS suffixes.
bool htmlIsLocalHostName(String host) {
  if (!host.contains('.')) return htmlIpLiteral(host) == null;
  final suffix = host.substring(host.lastIndexOf('.') + 1);
  return _localSuffixes.contains(suffix) ||
      host == 'home.arpa' ||
      host.endsWith('.home.arpa');
}

const _localSuffixes = {
  'localhost',
  'local',
  'internal',
  'lan',
  'home',
  'corp',
  'localdomain',
  'intranet',
  'private',
};

/// Whether the literal [host] is non-public: a local name or a non-public
/// IP literal. Names that need DNS are not judged here.
bool htmlIsPrivateLiteralHost(String host) {
  final normalized = htmlNormalizeHost(host);
  if (htmlIsLocalHostName(normalized)) return true;
  final address = htmlIpLiteral(normalized);
  return address != null && htmlIsNonPublicAddress(address);
}

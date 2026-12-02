import 'dart:typed_data';

import 'package:flutter_native_html/flutter_native_html.dart';
import 'package:flutter_test/flutter_test.dart';

class _CustomResolver extends DefaultHtmlImageResolver {
  const _CustomResolver();
}

void main() {
  test('resolvers with the same configuration are equal', () {
    // Built at runtime, as a host's build method would.
    DefaultHtmlImageResolver build() => DefaultHtmlImageResolver(
      allowRemoteImages: true,
      inlineAttachments: {
        'logo@example.com': Uint8List.fromList([1, 2, 3]),
      },
      maxInlineImageBytes: 1024,
    );
    final a = build();
    final b = build();
    expect(identical(a, b), isFalse);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(
      const HtmlRenderConfig().imageResolver,
      const DefaultHtmlImageResolver(),
    );
  });

  test('any configuration difference makes resolvers unequal', () {
    const base = DefaultHtmlImageResolver();
    final variants = <DefaultHtmlImageResolver>[
      const DefaultHtmlImageResolver(allowRemoteImages: true),
      DefaultHtmlImageResolver(
        inlineAttachments: {
          'a': Uint8List.fromList([1]),
        },
      ),
      const DefaultHtmlImageResolver(maxInlineImageBytes: 10),
      const DefaultHtmlImageResolver(maxRemoteImageBytes: 10),
      const DefaultHtmlImageResolver(maxDecodedImageDimension: 10),
      const DefaultHtmlImageResolver(maxDecodedImagePixels: 10),
      const DefaultHtmlImageResolver(decodeAtLayoutSize: false),
      const _CustomResolver(),
    ];
    for (final variant in variants) {
      expect(variant, isNot(base));
      expect(base, isNot(variant));
    }
  });

  test('attachments compare by content', () {
    DefaultHtmlImageResolver withBytes(List<int> bytes) =>
        DefaultHtmlImageResolver(
          inlineAttachments: {'logo': Uint8List.fromList(bytes)},
        );
    expect(withBytes([1, 2, 3]), withBytes([1, 2, 3]));
    expect(withBytes([1, 2, 3]), isNot(withBytes([1, 2, 4])));
    expect(
      withBytes([1, 2, 3]),
      isNot(
        DefaultHtmlImageResolver(
          inlineAttachments: {
            'other': Uint8List.fromList([1, 2, 3]),
          },
        ),
      ),
    );
  });
}

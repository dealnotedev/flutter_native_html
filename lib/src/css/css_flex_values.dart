import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'css_length.dart';
import 'css_math.dart';
import 'css_tokenizer.dart';
import 'css_values.dart';

/// CSS `flex-direction`: the main axis of a flex container and the
/// direction its items are placed in.
enum CssFlexDirection {
  /// `row`: the inline axis, in the text direction.
  row,

  /// `row-reverse`: the inline axis, against the text direction.
  rowReverse,

  /// `column`: the block axis, top to bottom.
  column,

  /// `column-reverse`: the block axis, bottom to top.
  columnReverse;

  /// Whether the main axis is vertical (`column`, `column-reverse`).
  bool get isColumn => this == column || this == columnReverse;

  /// Whether the items are placed against the axis direction.
  bool get isReverse => this == rowReverse || this == columnReverse;
}

/// CSS `flex-wrap`.
enum CssFlexWrap {
  /// `nowrap`: one line; the items shrink or overflow.
  nowrap,

  /// `wrap`: as many lines as needed, stacked from the cross-start edge.
  wrap,

  /// `wrap-reverse`: as many lines as needed, stacked from the cross-end
  /// edge (the first line at the bottom of a row container).
  wrapReverse,
}

/// The kind of flex container a `display` value makes.
enum CssFlexContainer {
  /// Not a flex container (any `display` but the flex ones).
  none,

  /// `display: flex` or `inline-flex` (and their `-webkit-` aliases).
  flex,

  /// The legacy `display: -webkit-box` or `-webkit-inline-box`: a flex
  /// container controlled by the `-webkit-box-*` properties, whose items do
  /// not shrink unless `-webkit-box-flex` says so.
  webkitBox,
}

/// A keyword of the CSS Box Alignment properties a flex container uses
/// (`justify-content`, `align-content`, `align-items`, `align-self`).
enum CssBoxAlignKeyword {
  /// `auto` (`align-self` only): the container's `align-items`.
  auto,

  /// `normal`: `stretch` for items and lines, `flex-start` for
  /// `justify-content`.
  normal,

  /// `stretch`.
  stretch,

  /// `flex-start`: the main-start or cross-start edge of the flex
  /// container, which the direction and `wrap-reverse` can flip.
  flexStart,

  /// `flex-end`.
  flexEnd,

  /// `start`: the start edge of the container's writing mode on that axis.
  start,

  /// `end`.
  end,

  /// `self-start`: the start edge of the item's own writing mode.
  selfStart,

  /// `self-end`.
  selfEnd,

  /// `left` (`justify-content` only; `start` in a column container).
  left,

  /// `right` (`justify-content` only; `start` in a column container).
  right,

  /// `center`.
  center,

  /// `baseline` or `first baseline`.
  baseline,

  /// `last baseline`.
  lastBaseline,

  /// `space-between`.
  spaceBetween,

  /// `space-around`.
  spaceAround,

  /// `space-evenly`.
  spaceEvenly,
}

/// A value of `justify-content`, `align-content`, `align-items` or
/// `align-self`: a [keyword] and whether overflow is [safe] (`safe center`
/// falls back to the start edge when the content does not fit).
@immutable
class CssBoxAlign {
  /// Creates an alignment value.
  const CssBoxAlign(this.keyword, {this.safe = false});

  /// `normal`.
  static const normal = CssBoxAlign(CssBoxAlignKeyword.normal);

  /// `auto`.
  static const auto = CssBoxAlign(CssBoxAlignKeyword.auto);

  /// The alignment keyword.
  final CssBoxAlignKeyword keyword;

  /// Whether `safe` was given: content that overflows is aligned to the
  /// start edge instead.
  final bool safe;

  @override
  bool operator ==(Object other) =>
      other is CssBoxAlign && other.keyword == keyword && other.safe == safe;

  @override
  int get hashCode => Object.hash(keyword, safe);

  @override
  String toString() => 'CssBoxAlign(${keyword.name}${safe ? ', safe' : ''})';
}

/// The computed flexbox properties of an element ([HtmlStyle.flexbox]),
/// beyond the factors and basis kept in their own [HtmlStyle] fields.
///
/// Every field is null when the property is not set; [merge] cascades a
/// later style's set fields over this one. The container fields matter on
/// a flex container, the item fields ([alignSelf], [order], [boxFlex],
/// [boxOrdinalGroup]) on its items.
@immutable
class CssFlexbox {
  /// Creates computed flexbox properties.
  const CssFlexbox({
    this.container,
    this.direction,
    this.wrap,
    this.justifyContent,
    this.alignItems,
    this.alignContent,
    this.alignSelf,
    this.order,
    this.rowGap,
    this.columnGap,
    this.boxOrient,
    this.boxReverse,
    this.boxPack,
    this.boxAlign,
    this.boxFlex,
    this.boxOrdinalGroup,
    this.lineClamp,
  });

  /// The kind of flex container the element's `display` makes it. Set
  /// whenever `display` is: [CssFlexContainer.none] for other values, so a
  /// later `display` overrides an earlier flex one.
  final CssFlexContainer? container;

  /// `flex-direction`.
  final CssFlexDirection? direction;

  /// `flex-wrap`.
  final CssFlexWrap? wrap;

  /// `justify-content`.
  final CssBoxAlign? justifyContent;

  /// `align-items`.
  final CssBoxAlign? alignItems;

  /// `align-content`.
  final CssBoxAlign? alignContent;

  /// `align-self` (an item property).
  final CssBoxAlign? alignSelf;

  /// `order` (an item property): items are placed in ascending order, ties
  /// in document order.
  final int? order;

  /// `row-gap`; null for `normal` (no gap in a flex container).
  final CssLength? rowGap;

  /// `column-gap`; null for `normal`.
  final CssLength? columnGap;

  /// `-webkit-box-orient` of a legacy box: [CssFlexDirection.row] for
  /// `horizontal`/`inline-axis`, [CssFlexDirection.column] for
  /// `vertical`/`block-axis`.
  final CssFlexDirection? boxOrient;

  /// `-webkit-box-direction: reverse`.
  final bool? boxReverse;

  /// `-webkit-box-pack`, as the `justify-content` it stands for.
  final CssBoxAlign? boxPack;

  /// `-webkit-box-align`, as the `align-items` it stands for.
  final CssBoxAlign? boxAlign;

  /// `-webkit-box-flex` (an item property of a legacy box): both its grow
  /// and its shrink factor.
  final double? boxFlex;

  /// `-webkit-box-ordinal-group` (an item property of a legacy box), its
  /// `order`.
  final int? boxOrdinalGroup;

  /// `-webkit-line-clamp`: the number of lines a vertical legacy box shows;
  /// null for `none`.
  final int? lineClamp;

  /// Whether no property is set.
  bool get isEmpty => this == const CssFlexbox();

  /// This value with [other]'s set fields cascaded over it.
  CssFlexbox merge(CssFlexbox? other) {
    if (other == null || other.isEmpty) return this;
    return CssFlexbox(
      container: other.container ?? container,
      direction: other.direction ?? direction,
      wrap: other.wrap ?? wrap,
      justifyContent: other.justifyContent ?? justifyContent,
      alignItems: other.alignItems ?? alignItems,
      alignContent: other.alignContent ?? alignContent,
      alignSelf: other.alignSelf ?? alignSelf,
      order: other.order ?? order,
      rowGap: other.rowGap ?? rowGap,
      columnGap: other.columnGap ?? columnGap,
      boxOrient: other.boxOrient ?? boxOrient,
      boxReverse: other.boxReverse ?? boxReverse,
      boxPack: other.boxPack ?? boxPack,
      boxAlign: other.boxAlign ?? boxAlign,
      boxFlex: other.boxFlex ?? boxFlex,
      boxOrdinalGroup: other.boxOrdinalGroup ?? boxOrdinalGroup,
      lineClamp: other.lineClamp ?? lineClamp,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CssFlexbox &&
      other.container == container &&
      other.direction == direction &&
      other.wrap == wrap &&
      other.justifyContent == justifyContent &&
      other.alignItems == alignItems &&
      other.alignContent == alignContent &&
      other.alignSelf == alignSelf &&
      other.order == order &&
      other.rowGap == rowGap &&
      other.columnGap == columnGap &&
      other.boxOrient == boxOrient &&
      other.boxReverse == boxReverse &&
      other.boxPack == boxPack &&
      other.boxAlign == boxAlign &&
      other.boxFlex == boxFlex &&
      other.boxOrdinalGroup == boxOrdinalGroup &&
      other.lineClamp == lineClamp;

  @override
  int get hashCode => Object.hash(
    container,
    direction,
    wrap,
    justifyContent,
    alignItems,
    alignContent,
    alignSelf,
    order,
    rowGap,
    columnGap,
    boxOrient,
    boxReverse,
    boxPack,
    boxAlign,
    boxFlex,
    boxOrdinalGroup,
    lineClamp,
  );
}

/// Parsers of the flexbox property values, and their mapping into a
/// [CssFlexbox]. Internal to the package.
class CssFlexValues {
  const CssFlexValues._();

  /// The `-webkit-` prefixed flexbox properties Chrome accepts as aliases
  /// of the standard ones.
  static const aliases = <String, String>{
    '-webkit-flex': 'flex',
    '-webkit-flex-direction': 'flex-direction',
    '-webkit-flex-wrap': 'flex-wrap',
    '-webkit-flex-flow': 'flex-flow',
    '-webkit-flex-grow': 'flex-grow',
    '-webkit-flex-shrink': 'flex-shrink',
    '-webkit-flex-basis': 'flex-basis',
    '-webkit-justify-content': 'justify-content',
    '-webkit-align-items': 'align-items',
    '-webkit-align-self': 'align-self',
    '-webkit-align-content': 'align-content',
    '-webkit-order': 'order',
  };

  /// The properties [apply] maps, with their initial values.
  static const initialValues = <String, String>{
    'flex-direction': 'row',
    'flex-wrap': 'nowrap',
    'justify-content': 'normal',
    'align-items': 'normal',
    'align-content': 'normal',
    'align-self': 'auto',
    'order': '0',
    'row-gap': 'normal',
    'column-gap': 'normal',
    '-webkit-box-orient': 'horizontal',
    '-webkit-box-direction': 'normal',
    '-webkit-box-pack': 'start',
    '-webkit-box-align': 'stretch',
    '-webkit-box-flex': '0',
    '-webkit-box-ordinal-group': '1',
    '-webkit-line-clamp': 'none',
  };

  /// The flex container kind of a `display` keyword (as
  /// [CssValues.displayKeyword] returns it).
  static CssFlexContainer containerOf(String? displayKeyword) =>
      switch (displayKeyword) {
        'flex' || 'inline-flex' => CssFlexContainer.flex,
        '-webkit-box' || '-webkit-inline-box' => CssFlexContainer.webkitBox,
        _ => CssFlexContainer.none,
      };

  /// `flex-direction`.
  static CssFlexDirection? direction(String value) =>
      switch (CssValues.keyword(value)) {
        'row' => CssFlexDirection.row,
        'row-reverse' => CssFlexDirection.rowReverse,
        'column' => CssFlexDirection.column,
        'column-reverse' => CssFlexDirection.columnReverse,
        _ => null,
      };

  /// `flex-wrap`.
  static CssFlexWrap? wrap(String value) => switch (CssValues.keyword(value)) {
    'nowrap' => CssFlexWrap.nowrap,
    'wrap' => CssFlexWrap.wrap,
    'wrap-reverse' => CssFlexWrap.wrapReverse,
    _ => null,
  };

  /// `flex-flow: <direction> || <wrap>` as its two longhands (the missing
  /// one at its initial value), or null when invalid.
  static Map<String, String>? flexFlow(String value) {
    final words = CssValues.words(value);
    if (words.isEmpty || words.length > 2) return null;
    String? direction, wrap;
    for (final word in words) {
      final name = CssValues.ident(word);
      if (name == null) return null;
      if (direction == null && CssFlexValues.direction(name) != null) {
        direction = name;
      } else if (wrap == null && CssFlexValues.wrap(name) != null) {
        wrap = name;
      } else {
        return null;
      }
    }
    return {
      'flex-direction': direction ?? 'row',
      'flex-wrap': wrap ?? 'nowrap',
    };
  }

  /// `justify-content`.
  static CssBoxAlign? justifyContent(String value) => _align(value, const {
    'normal': CssBoxAlignKeyword.normal,
    'stretch': CssBoxAlignKeyword.stretch,
    'space-between': CssBoxAlignKeyword.spaceBetween,
    'space-around': CssBoxAlignKeyword.spaceAround,
    'space-evenly': CssBoxAlignKeyword.spaceEvenly,
  }, _contentPositions..addAll(_leftRight));

  /// `align-content`.
  static CssBoxAlign? alignContent(String value) => _align(
    value,
    const {
      'normal': CssBoxAlignKeyword.normal,
      'stretch': CssBoxAlignKeyword.stretch,
      'space-between': CssBoxAlignKeyword.spaceBetween,
      'space-around': CssBoxAlignKeyword.spaceAround,
      'space-evenly': CssBoxAlignKeyword.spaceEvenly,
    },
    _contentPositions,
    baselines: true,
  );

  /// `align-items`.
  static CssBoxAlign? alignItems(String value) => _align(
    value,
    const {
      'normal': CssBoxAlignKeyword.normal,
      'stretch': CssBoxAlignKeyword.stretch,
    },
    _selfPositions,
    baselines: true,
  );

  /// `align-self`.
  static CssBoxAlign? alignSelf(String value) => _align(
    value,
    const {
      'auto': CssBoxAlignKeyword.auto,
      'normal': CssBoxAlignKeyword.normal,
      'stretch': CssBoxAlignKeyword.stretch,
    },
    _selfPositions,
    baselines: true,
  );

  static Map<String, CssBoxAlignKeyword> get _contentPositions => {
    'center': CssBoxAlignKeyword.center,
    'start': CssBoxAlignKeyword.start,
    'end': CssBoxAlignKeyword.end,
    'flex-start': CssBoxAlignKeyword.flexStart,
    'flex-end': CssBoxAlignKeyword.flexEnd,
  };

  static const _leftRight = {
    'left': CssBoxAlignKeyword.left,
    'right': CssBoxAlignKeyword.right,
  };

  static Map<String, CssBoxAlignKeyword> get _selfPositions => {
    ..._contentPositions,
    'self-start': CssBoxAlignKeyword.selfStart,
    'self-end': CssBoxAlignKeyword.selfEnd,
  };

  /// One alignment value: a lone keyword of [plain], `[safe | unsafe]?`
  /// followed by a keyword of [positions], or (with [baselines])
  /// `[first | last]? baseline`.
  static CssBoxAlign? _align(
    String value,
    Map<String, CssBoxAlignKeyword> plain,
    Map<String, CssBoxAlignKeyword> positions, {
    bool baselines = false,
  }) {
    final words = [for (final word in CssValues.words(value)) word];
    if (words.isEmpty || words.length > 2) return null;
    final names = [for (final word in words) CssValues.ident(word)];
    if (names.contains(null)) return null;
    if (names.length == 1) {
      final name = names.single!;
      if (plain[name] case final keyword?) return CssBoxAlign(keyword);
      if (positions[name] case final keyword?) return CssBoxAlign(keyword);
      if (baselines && name == 'baseline') {
        return const CssBoxAlign(CssBoxAlignKeyword.baseline);
      }
      return null;
    }
    final (first, second) = (names.first!, names.last!);
    if (baselines && second == 'baseline') {
      return switch (first) {
        'first' => const CssBoxAlign(CssBoxAlignKeyword.baseline),
        'last' => const CssBoxAlign(CssBoxAlignKeyword.lastBaseline),
        _ => null,
      };
    }
    if (first != 'safe' && first != 'unsafe') return null;
    final keyword = positions[second];
    return keyword == null ? null : CssBoxAlign(keyword, safe: first == 'safe');
  }

  /// `order` and `-webkit-box-ordinal-group`: an `<integer>` (a math
  /// function rounds to one), clamped to what a layout can sort.
  static int? integer(String value, {int? min}) {
    final component = CssValues.single(value);
    if (component == null) return null;
    double? number;
    if (component is CssNumberToken) {
      if (!component.isInteger) return null;
      number = component.value;
    } else if (component is CssFunction) {
      number = CssMathExpression.tryParse(
        component,
        CssMathType.number,
      )?.evaluate();
      if (number != null) number = number.roundToDouble();
    }
    if (number == null || number.isNaN) return null;
    if (min != null && number < min) return null;
    const limit = 1 << 30;
    return number.clamp(-limit, limit).toInt();
  }

  /// `row-gap` / `column-gap`: null for `normal`, a non-negative length or
  /// percentage otherwise. The outer null means invalid.
  static CssLength? Function()? gap(String value) {
    if (CssValues.keyword(value) == 'normal') return () => null;
    final length = CssValues.lengthOf(value, negative: false);
    return length == null || length.isAuto ? null : () => length;
  }

  /// `-webkit-box-orient`.
  static CssFlexDirection? boxOrient(String value) =>
      switch (CssValues.keyword(value)) {
        'horizontal' || 'inline-axis' => CssFlexDirection.row,
        'vertical' || 'block-axis' => CssFlexDirection.column,
        _ => null,
      };

  /// `-webkit-box-pack`, as a `justify-content` value.
  static CssBoxAlign? boxPack(String value) =>
      switch (CssValues.keyword(value)) {
        'start' => const CssBoxAlign(CssBoxAlignKeyword.flexStart),
        'end' => const CssBoxAlign(CssBoxAlignKeyword.flexEnd),
        'center' => const CssBoxAlign(CssBoxAlignKeyword.center),
        'justify' => const CssBoxAlign(CssBoxAlignKeyword.spaceBetween),
        _ => null,
      };

  /// `-webkit-box-align`, as an `align-items` value.
  static CssBoxAlign? boxAlign(String value) =>
      switch (CssValues.keyword(value)) {
        'stretch' => const CssBoxAlign(CssBoxAlignKeyword.stretch),
        'start' => const CssBoxAlign(CssBoxAlignKeyword.flexStart),
        'end' => const CssBoxAlign(CssBoxAlignKeyword.flexEnd),
        'center' => const CssBoxAlign(CssBoxAlignKeyword.center),
        'baseline' => const CssBoxAlign(CssBoxAlignKeyword.baseline),
        _ => null,
      };

  /// `-webkit-line-clamp`: a positive integer, or 0 for `none`; null when
  /// invalid.
  static int? lineClamp(String value) {
    if (CssValues.keyword(value) == 'none') return 0;
    return integer(value, min: 1);
  }

  /// Whether `property: value` is valid for one of the properties [apply]
  /// maps (not a CSS-wide keyword); null when [property] is not one of
  /// them.
  static bool? isValid(String property, String value) => switch (property) {
    'flex-direction' => direction(value) != null,
    'flex-wrap' => wrap(value) != null,
    'justify-content' => justifyContent(value) != null,
    'align-items' => alignItems(value) != null,
    'align-content' => alignContent(value) != null,
    'align-self' => alignSelf(value) != null,
    'order' => integer(value) != null,
    'row-gap' || 'column-gap' => gap(value) != null,
    '-webkit-box-orient' => boxOrient(value) != null,
    '-webkit-box-direction' => switch (CssValues.keyword(value)) {
      'normal' || 'reverse' => true,
      _ => false,
    },
    '-webkit-box-pack' => boxPack(value) != null,
    '-webkit-box-align' => boxAlign(value) != null,
    '-webkit-box-flex' => CssValues.numberOf(value, min: 0) != null,
    '-webkit-box-ordinal-group' => integer(value, min: 1) != null,
    '-webkit-line-clamp' => lineClamp(value) != null,
    _ => null,
  };

  /// [current] with `property: value` applied, or null when [property] is
  /// not one of the properties this maps. An invalid value leaves
  /// [current] unchanged.
  static CssFlexbox? apply(CssFlexbox current, String property, String value) {
    CssFlexbox set(CssFlexbox change) => current.merge(change);
    switch (property) {
      case 'display':
        if (CssValues.display(value) == null) return current;
        return set(
          CssFlexbox(container: containerOf(CssValues.displayKeyword(value))),
        );
      case 'flex-direction':
        return set(CssFlexbox(direction: direction(value)));
      case 'flex-wrap':
        return set(CssFlexbox(wrap: wrap(value)));
      case 'justify-content':
        return set(CssFlexbox(justifyContent: justifyContent(value)));
      case 'align-items':
        return set(CssFlexbox(alignItems: alignItems(value)));
      case 'align-content':
        return set(CssFlexbox(alignContent: alignContent(value)));
      case 'align-self':
        return set(CssFlexbox(alignSelf: alignSelf(value)));
      case 'order':
        return set(CssFlexbox(order: integer(value)));
      case 'row-gap' || 'column-gap':
        final parsed = gap(value);
        if (parsed == null) return current;
        // `normal` must override an earlier gap: zero is its used value.
        final length = parsed() ?? CssLength.zero;
        return set(
          property == 'row-gap'
              ? CssFlexbox(rowGap: length)
              : CssFlexbox(columnGap: length),
        );
      case '-webkit-box-orient':
        return set(CssFlexbox(boxOrient: boxOrient(value)));
      case '-webkit-box-direction':
        return set(
          CssFlexbox(
            boxReverse: switch (CssValues.keyword(value)) {
              'normal' => false,
              'reverse' => true,
              _ => null,
            },
          ),
        );
      case '-webkit-box-pack':
        return set(CssFlexbox(boxPack: boxPack(value)));
      case '-webkit-box-align':
        return set(CssFlexbox(boxAlign: boxAlign(value)));
      case '-webkit-box-flex':
        final flex = CssValues.numberOf(value, min: 0);
        return set(
          CssFlexbox(
            boxFlex: flex == null
                ? null
                : math.min(flex, CssMathExpression.maxMagnitude),
          ),
        );
      case '-webkit-box-ordinal-group':
        return set(CssFlexbox(boxOrdinalGroup: integer(value, min: 1)));
      case '-webkit-line-clamp':
        return set(CssFlexbox(lineClamp: lineClamp(value)));
    }
    return null;
  }

  /// [current] with [property] inherited from [parent] (the CSS-wide
  /// `inherit`), or null when [property] is not one this maps.
  static CssFlexbox? inherit(
    CssFlexbox current,
    String property,
    CssFlexbox? parent,
  ) {
    if (!initialValues.containsKey(property) && property != 'display') {
      return null;
    }
    final from = parent ?? const CssFlexbox();
    final inherited = switch (property) {
      'display' => CssFlexbox(container: from.container),
      'flex-direction' => CssFlexbox(direction: from.direction),
      'flex-wrap' => CssFlexbox(wrap: from.wrap),
      'justify-content' => CssFlexbox(justifyContent: from.justifyContent),
      'align-items' => CssFlexbox(alignItems: from.alignItems),
      'align-content' => CssFlexbox(alignContent: from.alignContent),
      'align-self' => CssFlexbox(alignSelf: from.alignSelf),
      'order' => CssFlexbox(order: from.order),
      'row-gap' => CssFlexbox(rowGap: from.rowGap),
      'column-gap' => CssFlexbox(columnGap: from.columnGap),
      '-webkit-box-orient' => CssFlexbox(boxOrient: from.boxOrient),
      '-webkit-box-direction' => CssFlexbox(boxReverse: from.boxReverse),
      '-webkit-box-pack' => CssFlexbox(boxPack: from.boxPack),
      '-webkit-box-align' => CssFlexbox(boxAlign: from.boxAlign),
      '-webkit-box-flex' => CssFlexbox(boxFlex: from.boxFlex),
      '-webkit-box-ordinal-group' => CssFlexbox(
        boxOrdinalGroup: from.boxOrdinalGroup,
      ),
      _ => CssFlexbox(lineClamp: from.lineClamp),
    };
    // A parent without the property set has its initial value.
    if (inherited.isEmpty) {
      final initial = initialValues[property];
      return initial == null ? current : apply(current, property, initial);
    }
    return current.merge(inherited);
  }
}

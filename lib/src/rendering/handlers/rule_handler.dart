import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;

import '../../css/css_length.dart';
import '../../css/html_style.dart';
import '../element_handler.dart';
import '../html_build_result.dart';
import '../html_render_context.dart';

/// Renders `<hr>` the way a browser does: an empty block box whose borders
/// and background draw the rule.
///
/// The user-agent rule is `1px` gray borders around no content (`2px`
/// tall), with `0.5em` vertical margins and `auto` horizontal ones, so a
/// narrower rule (`width="50%"`) is centred. Author CSS and the legacy
/// attributes (`size`, `color`, `noshade`, `width`, `align`) change those
/// borders, the content height and the background through the cascade:
/// `hr{border:0;border-bottom:2px solid red}` draws a 2px red line, the
/// `hr{border:none;height:2px;background:#e0e0e0}` reset idiom a 2px gray
/// bar, and `<hr size=6 noshade>` a solid 6px bar.
class RuleHandler extends HtmlElementHandler {
  const RuleHandler();

  @override
  Set<String> get tags => const {'hr'};

  @override
  List<HtmlBuildResult> build(dom.Element element, HtmlRenderContext context) {
    final style = context.style;
    // The content height: an absolute CSS height (a percentage of an auto
    // height container is auto, that is 0).
    var contentHeight = 0.0;
    final height = style.height;
    if (height != null &&
        !height.isAuto &&
        height.unit != CssLengthUnit.percent) {
      final px = height.resolve(
        fontSize: style.resolvedFontSize,
        rootFontSize: context.config.baseFontSize,
      );
      if (px != null && px.isFinite && px > 0) contentHeight = px;
    }
    // The vertical margins (0.5em of the rule's font size) collapse with
    // the blocks around it.
    return [
      context.decorateBlock(
        SizedBox(height: contentHeight),
        box: HtmlStyle(
          fontSize: style.fontSize,
          margin: style.margin,
          padding: style.padding,
          borders: style.borders,
          backgroundColor: style.backgroundColor,
          width: style.width,
          minWidth: style.minWidth,
          maxWidth: style.maxWidth,
          opacity: style.opacity,
          visibilityHidden: style.visibilityHidden,
          boxSizing: style.boxSizing,
          float: style.float,
        ),
      ),
    ];
  }
}

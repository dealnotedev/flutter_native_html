import 'package:material_ui/material_ui.dart';
import 'package:flutter_native_html/flutter_native_html.dart';

void main() => runApp(const EmailReaderExample());

class EmailReaderExample extends StatelessWidget {
  const EmailReaderExample({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        appBar: AppBar(title: const Text('Workshop reminder')),
        body: Builder(
          builder: (context) => HtmlEmailScrollView(
            html: _message,
            config: HtmlRenderConfig(
              brightness: Theme.of(context).brightness,
              fallbackHorizontalPadding: 16,
            ),
          ),
        ),
      ),
    );
  }
}

const _message = '''
<!doctype html>
<html lang="en">
  <body>
    <h1>Bring a small project</h1>
    <p>We'll compare notes and work through a few examples together.</p>
    <p><a href="#schedule">See the schedule</a></p>
    <h2 id="schedule">Schedule</h2>
    <ul>
      <li><strong>10:00</strong> Welcome and setup</li>
      <li><strong>10:30</strong> Project workshop</li>
    </ul>
  </body>
</html>
''';

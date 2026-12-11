import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'ui.dart';

/// Opening the app, and waiting for the dashboard. The mark sits dead centre,
/// where Android's own splash has just shown it; the rest arrives around it.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const AirScreen(edgeAtBottom: true, child: SplashBody());
}

class SplashBody extends StatelessWidget {
  const SplashBody({super.key});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final middle = box.maxHeight / 2;
      return Stack(
        children: [
          const Center(child: Mark(size: 96)),
          Positioned(
            left: 0,
            right: 0,
            top: middle + 68,
            child: Arrive(
              after: 150,
              child: Column(
                children: [
                  Text('MailLess', style: headline(context, 32)),
                  const SizedBox(height: 8),
                  Text(
                    'Your mail keeps arriving.',
                    style: TextStyle(color: context.paint.muted),
                  ),
                ],
              ),
            ),
          ),
          const Positioned(
            left: 0,
            right: 0,
            bottom: 64,
            child: Center(child: Sending$()),
          ),
        ],
      );
    },
  );
}

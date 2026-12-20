// © 2026 عصام ماجد رشاد حمود المليكي — ASM المحاسب العربي | ASM Arabic Accountant. جميع الحقوق محفوظة.
// زر ASM AI العائم: مكوّن واحد على مستوى التطبيق (يُركَّب مرة في MaterialApp.builder) فيظهر في كل الشاشات الحالية والمستقبلية.
import 'package:flutter/material.dart';
import 'db.dart';
import 'screens_sys.dart';
import 'ui_kit.dart';

final navKey = GlobalKey<NavigatorState>();
final routeTick = ValueNotifier<int>(0);
final aiOpen = ValueNotifier<bool>(false);

class AiRouteObserver extends NavigatorObserver {
  void _bump() => WidgetsBinding.instance.addPostFrameCallback((_) => routeTick.value++);
  @override
  void didPush(Route route, Route? previousRoute) => _bump();
  @override
  void didPop(Route route, Route? previousRoute) => _bump();
  @override
  void didRemove(Route route, Route? previousRoute) => _bump();
}

Future<void> openAiSheet() async {
  final c = navKey.currentContext;
  if (c == null || aiOpen.value) return;
  aiOpen.value = true;
  await showModalBottomSheet(
      context: c,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => SizedBox(height: MediaQuery.of(ctx).size.height * 0.72, child: const AiScreen(sheet: true)));
  aiOpen.value = false;
}

Future<void> openAiFull() async {
  final c = navKey.currentContext;
  if (c == null) return;
  aiOpen.value = true;
  await Navigator.of(c).push(MaterialPageRoute(builder: (_) => const AiScreen()));
  aiOpen.value = false;
}

class AiOverlay extends StatefulWidget {
  final Widget child;
  const AiOverlay({super.key, required this.child});
  @override
  State<AiOverlay> createState() => _AiOverlayState();
}

class _AiOverlayState extends State<AiOverlay> {
  double fx = double.tryParse(Cfg.get('ai_fab_x', '0.03')) ?? 0.03;
  double fy = double.tryParse(Cfg.get('ai_fab_y', '0.62')) ?? 0.62;
  static const size = 46.0;

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      widget.child,
      ValueListenableBuilder<int>(
          valueListenable: routeTick,
          builder: (c, _, __) => ValueListenableBuilder<int>(
              valueListenable: appTick,
              builder: (c, _, __) => ValueListenableBuilder<bool>(
                  valueListenable: aiOpen,
                  builder: (c, open, _) {
                    final mq = MediaQuery.of(c);
                    final keyboard = mq.viewInsets.bottom > 0;
                    if (open || keyboard || Session.user == null || !can('ai') || !Cfg.on('ai_fab', true)) return const SizedBox.shrink();
                    final w = mq.size.width, h = mq.size.height;
                    final left = (fx * (w - size)).clamp(0.0, w - size).toDouble();
                    final top = (fy * (h - size - mq.padding.vertical)).clamp(mq.padding.top, h - size - mq.padding.bottom).toDouble();
                    return Positioned(
                        left: left,
                        top: top,
                        child: GestureDetector(
                            onPanUpdate: (d) => setState(() {
                                  fx = ((left + d.delta.dx) / (w - size)).clamp(0.0, 1.0);
                                  fy = ((top + d.delta.dy) / (h - size - mq.padding.vertical)).clamp(0.0, 1.0);
                                }),
                            onPanEnd: (_) async {
                              await Cfg.set('ai_fab_x', fx.toStringAsFixed(3));
                              await Cfg.set('ai_fab_y', fy.toStringAsFixed(3));
                            },
                            child: Opacity(
                                opacity: 0.88,
                                child: Material(
                                    color: Theme.of(c).colorScheme.primary,
                                    shape: const CircleBorder(),
                                    elevation: 4,
                                    child: InkWell(
                                        customBorder: const CircleBorder(),
                                        onTap: openAiSheet,
                                        child: SizedBox(width: size, height: size, child: Icon(Icons.auto_awesome, color: Theme.of(c).colorScheme.onPrimary)))))));
                  }))),
    ]);
  }
}

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../services/notification_api.dart';
import '../theme/app_colors.dart';

/// Single shared source of truth for the unread count, so every bell (and the
/// notifications list) always agrees. Polls every 15s while at least one bell
/// is on screen, and again whenever the app returns to the foreground.
class NotificationCounter with WidgetsBindingObserver {
  NotificationCounter._();
  static final NotificationCounter instance = NotificationCounter._();

  final ValueNotifier<int> count = ValueNotifier<int>(0);
  Timer? _timer;
  int _attached = 0;

  void attach() {
    _attached++;
    if (_attached == 1) {
      WidgetsBinding.instance.addObserver(this);
      _timer = Timer.periodic(const Duration(seconds: 15), (_) => refresh());
    }
    refresh();
  }

  void detach() {
    _attached--;
    if (_attached <= 0) {
      _attached = 0;
      WidgetsBinding.instance.removeObserver(this);
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  Future<void> refresh() async {
    try {
      final c = await NotificationApi.unreadCount();
      if (c != count.value) count.value = c;
    } catch (e) {
      debugPrint('NotificationCounter: unread-count failed: $e');
    }
  }
}

/// Bell icon with an unread-count badge.
class NotificationBell extends StatefulWidget {
  final FutureOr<void> Function() onPressed;
  final Color? color;
  const NotificationBell({super.key, required this.onPressed, this.color});

  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> {
  @override
  void initState() {
    super.initState();
    NotificationCounter.instance.attach();
  }

  @override
  void dispose() {
    NotificationCounter.instance.detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: NotificationCounter.instance.count,
      builder: (context, count, _) => IconButton(
        onPressed: () async {
          await widget.onPressed();
          NotificationCounter.instance.refresh();
        },
        icon: Stack(
          clipBehavior: Clip.none,
          children: [
            Icon(
              count > 0 ? Icons.notifications_rounded : Icons.notifications_none_rounded,
              color: widget.color,
            ),
            if (count > 0)
              Positioned(
                right: -4,
                top: -4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  constraints: const BoxConstraints(minWidth: 15, minHeight: 15),
                  decoration: BoxDecoration(color: AppColors.signalRed, borderRadius: BorderRadius.circular(99)),
                  child: Text(
                    count > 99 ? '99+' : '$count',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700, height: 1.2),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

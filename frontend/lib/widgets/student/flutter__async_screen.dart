import 'package:flutter/material.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';

/// Shared loading / error / retry shell for screens that load real data from
/// the API (as opposed to the static dummy-data screens elsewhere in this
/// app). Wraps a `Future<T> Function()` loader and rebuilds [builder] with
/// the result; supports pull-to-refresh and a friendly retry state instead
/// of every screen hand-rolling its own spinner/error boilerplate.
class AsyncScreen<T> extends StatefulWidget {
  final Future<T> Function() loader;
  final Widget Function(BuildContext context, T data, VoidCallback reload) builder;
  final String errorMessage;

  const AsyncScreen({
    super.key,
    required this.loader,
    required this.builder,
    this.errorMessage = 'Could not load this right now. Pull down to retry.',
  });

  @override
  State<AsyncScreen<T>> createState() => _AsyncScreenState<T>();
}

class _AsyncScreenState<T> extends State<AsyncScreen<T>> {
  bool _loading = true;
  String? _error;
  T? _data;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.loader();
      if (!mounted) return;
      setState(() {
        _data = result;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = widget.errorMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return ColoredBox(
        color: AppTheme.adapt(AppColors.surface50),
        child: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return ColoredBox(
        color: AppTheme.adapt(AppColors.surface50),
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            children: [
              const SizedBox(height: 80),
              Icon(Icons.wifi_off_rounded, size: 40, color: AppTheme.adaptText(AppColors.ink400)),
              const SizedBox(height: 12),
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: AppTheme.body(size: 13, color: AppColors.ink500),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return ColoredBox(
      color: AppTheme.adapt(AppColors.surface50),
      child: RefreshIndicator(
        onRefresh: _load,
        child: widget.builder(context, _data as T, _load),
      ),
    );
  }
}

/// Shown in place of a screen's content when the logged-in user has no
/// resolved studentId/teacherId (see AuthState) to fetch data for.
class UnlinkedAccountNotice extends StatelessWidget {
  final String message;
  const UnlinkedAccountNotice({
    super.key,
    this.message = "We couldn't link your login to a record. Please contact your college admin.",
  });

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppTheme.adapt(AppColors.surface50),
      child: ListView(
        children: [
          const SizedBox(height: 80),
          Icon(Icons.link_off_rounded, size: 40, color: AppTheme.adaptText(AppColors.ink400)),
          const SizedBox(height: 12),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: AppTheme.body(size: 13, color: AppColors.ink500),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
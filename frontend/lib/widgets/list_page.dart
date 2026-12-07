import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'primitives.dart';

/// Generic searchable list screen used for most "index" pages across every
/// portal (Colleges, Teachers, Students, Payroll rows, Placements, etc).
/// Mirrors the web app's shared <ListPage/> component.
class AppListPage<T> extends StatefulWidget {
  final String eyebrow;
  final String title;
  final String? description;
  final List<StatTile> stats;
  final List<T> items;
  final String Function(T) searchKey;
  final Widget Function(BuildContext, T) itemBuilder;
  final String? addLabel;
  final VoidCallback? onAdd;
  final IconData emptyIcon;

  const AppListPage({
    super.key,
    required this.eyebrow,
    required this.title,
    this.description,
    this.stats = const [],
    required this.items,
    required this.searchKey,
    required this.itemBuilder,
    this.addLabel,
    this.onAdd,
    this.emptyIcon = Icons.inbox_rounded,
  });

  @override
  State<AppListPage<T>> createState() => _AppListPageState<T>();
}

class _AppListPageState<T> extends State<AppListPage<T>> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final filtered = query.isEmpty
        ? widget.items
        : widget.items
            .where((e) => widget.searchKey(e).toLowerCase().contains(query.toLowerCase()))
            .toList();

    return Material(
      color: Colors.transparent,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          PageHeader(
            eyebrow: widget.eyebrow,
            title: widget.title,
            description: widget.description,
            action: widget.addLabel != null
                ? AppButton(
                    label: widget.addLabel!,
                    small: true,
                    icon: Icons.add_rounded,
                    onPressed: widget.onAdd ??
                        () => toast(context, '${widget.addLabel} — demo action'),
                  )
                : null,
          ),
          if (widget.stats.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(
                height: 84,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: widget.stats.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (_, i) => SizedBox(width: 130, child: widget.stats[i]),
                ),
              ),
            ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              decoration: BoxDecoration(
                color: AppTheme.adapt(AppColors.surface0),
                borderRadius: BorderRadius.circular(kRadiusMd),
                border: Border.all(color: AppTheme.adapt(AppColors.surface300)),
              ),
              child: TextField(
                onChanged: (v) => setState(() => query = v),
                style: AppTheme.body(size: 13.5),
                decoration: InputDecoration(
                  hintText: 'Search...',
                  hintStyle: AppTheme.body(size: 13, color: AppColors.ink400),
                  prefixIcon: const Icon(Icons.search_rounded, size: 19, color: AppColors.ink500),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  errorBorder: InputBorder.none,
                  focusedErrorBorder: InputBorder.none,
                  filled: false,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (filtered.isEmpty)
            EmptyState(
              icon: widget.emptyIcon,
              title: 'No results found',
              subtitle: 'Try adjusting your search.',
            )
          else
            ...filtered.map((e) => Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: widget.itemBuilder(context, e),
                )),
        ],
      ),
    );
  }
}

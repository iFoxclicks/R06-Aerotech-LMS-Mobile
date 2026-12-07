import 'package:flutter/material.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

class _Q {
  final String text;
  final List<String> options;
  const _Q(this.text, this.options);
}

const _questions = [
  _Q('Which data structure uses FIFO ordering?', ['Stack', 'Queue', 'Tree', 'Graph']),
  _Q('What is the time complexity of binary search?', ['O(n)', 'O(log n)', 'O(n²)', 'O(1)']),
  _Q('A BST guarantees O(log n) lookup in all cases.', ['True', 'False']),
  _Q('Which traversal visits the root node first?', ['In-order', 'Pre-order', 'Post-order', 'Level-order']),
  _Q('Which sorting algorithm has the best average case?', ['Bubble Sort', 'Quick Sort', 'Selection Sort', 'Insertion Sort']),
];

class StudentAssessmentFlow extends StatefulWidget {
  const StudentAssessmentFlow({super.key});

  @override
  State<StudentAssessmentFlow> createState() => _StudentAssessmentFlowState();
}

class _StudentAssessmentFlowState extends State<StudentAssessmentFlow> {
  int index = 0;
  final answers = <int, int>{};
  bool finished = false;

  void _select(int optionIndex) {
    setState(() => answers[index] = optionIndex);
  }

  void _next() {
    if (index < _questions.length - 1) {
      setState(() => index++);
    } else {
      setState(() => finished = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (finished) return _buildResult(context);

    final q = _questions[index];
    final progress = (index + 1) / _questions.length;

    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      appBar: AppBar(
        title: const Text('Unit 2 Assessment'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Row(
                children: [
                  const Icon(Icons.timer_outlined, size: 16, color: AppColors.signalRed),
                  const SizedBox(width: 4),
                  Text('18:42', style: AppTheme.mono(size: 12.5, weight: FontWeight.w600, color: AppColors.signalRed)),
                ],
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                backgroundColor: AppTheme.adapt(AppColors.surface200),
                valueColor: const AlwaysStoppedAnimation(AppColors.gold400),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('Question ${index + 1} of ${_questions.length}',
                  style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                AppCard(
                  child: Text(q.text, style: AppTheme.display(size: 16)),
                ),
                const SizedBox(height: 16),
                ...List.generate(q.options.length, (i) {
                  final selected = answers[index] == i;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(kRadiusMd),
                      onTap: () => _select(i),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: selected ? AppColors.gold50 : AppTheme.adapt(AppColors.surface0),
                          borderRadius: BorderRadius.circular(kRadiusMd),
                          border: Border.all(color: selected ? AppColors.gold400 : AppTheme.adapt(AppColors.surface300), width: selected ? 1.5 : 1),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 22,
                              height: 22,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: selected ? AppColors.gold400 : Colors.transparent,
                                border: Border.all(color: selected ? AppColors.gold400 : AppColors.mist300, width: 1.5),
                              ),
                              child: selected ? Icon(Icons.check_rounded, size: 15, color: Colors.white) : null,
                            ),
                            const SizedBox(width: 12),
                            Expanded(child: Text(q.options[i], style: AppTheme.body(size: 13.5, color: AppColors.ink800))),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: AppButton(
                label: index < _questions.length - 1 ? 'Next Question' : 'Submit Assessment',
                fullWidth: true,
                icon: Icons.arrow_forward_rounded,
                onPressed: answers.containsKey(index) ? _next : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResult(BuildContext context) {
    const score = 84;
    const passed = score >= 80;
    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      appBar: AppBar(title: const Text('Result')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: (passed ? AppColors.signalGreen : AppColors.signalRed).withOpacity(0.10),
                ),
                child: Icon(
                  passed ? Icons.emoji_events_rounded : Icons.replay_rounded,
                  color: passed ? AppColors.signalGreen : AppColors.signalRed,
                  size: 46,
                ),
              ),
              const SizedBox(height: 18),
              Text('$score%', style: AppTheme.display(size: 34, weight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                passed ? 'Great job! Next unit unlocked.' : 'Score below 80% — next unit stays locked.',
                textAlign: TextAlign.center,
                style: AppTheme.body(size: 13, color: AppColors.ink600),
              ),
              if (passed) ...[
                const SizedBox(height: 14),
                const AppBadge('Appreciation Certificate Earned', tone: AppColors.gold600),
              ],
              const SizedBox(height: 26),
              AppButton(
                label: passed ? 'Continue to Next Unit' : 'Retry Assessment',
                fullWidth: true,
                onPressed: () => Navigator.pop(context),
              ),
              const SizedBox(height: 10),
              AppButton(
                label: 'Back to Dashboard',
                fullWidth: true,
                variant: AppBtnVariant.secondary,
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

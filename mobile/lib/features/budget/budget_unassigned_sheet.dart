import 'package:flutter/material.dart';
import '../../shared/coach_marks/coach_mark_button.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/currency/currency_format.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../category/category_style.dart';
import 'cubit/budget_cubit.dart';

/// Các danh mục có chi tiêu trong tháng nhưng chưa thuộc hũ nào; chọn một hũ để xếp từng danh mục vào.
Future<void> showUnassignedSheet(BuildContext context) {
  final cubit = context.read<BudgetCubit>();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.hero))),
    builder: (_) => BlocProvider.value(value: cubit, child: const _UnassignedSheet()),
  );
}

class _UnassignedSheet extends StatefulWidget {
  const _UnassignedSheet();

  @override
  State<_UnassignedSheet> createState() => _UnassignedSheetState();
}

class _UnassignedSheetState extends State<_UnassignedSheet> {
  // Mục tiêu của coach marks.
  final GlobalKey _listKey = GlobalKey();

  List<CoachStep> _coachSteps() => [
        CoachStep(
          title: 'Chưa vào hũ nào',
          description: 'Đây là các danh mục có chi tiêu trong tháng nhưng chưa được tính vào hũ nào.',
        ),
        CoachStep(
          target: _listKey, title: 'Xếp vào hũ',
          description: 'Bấm "Chọn hũ" ở từng dòng để chuyển danh mục vào hũ phù hợp.',
        ),
      ];

  /// Chọn hũ đích rồi chuyển danh mục vào. Hũ tổng không nhận danh mục riêng nên không có trong danh sách.
  Future<void> _assign(BuildContext context, UnassignedSpend u, List<BudgetData> jars) async {
    final cubit = context.read<BudgetCubit>();
    final target = await showDialog<BudgetData>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Xếp "${u.category.name}" vào hũ'),
        children: [
          for (final j in jars)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, j),
              child: Text(j.name, style: const TextStyle(fontSize: 15)),
            ),
        ],
      ),
    );
    if (target != null) await cubit.moveCategory(u.category.syncId, target.jar.syncId);
  }

  @override
  Widget build(BuildContext context) {
    final money = CurrencyFormat.vnd;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: BlocBuilder<BudgetCubit, BudgetState>(
            builder: (context, state) {
              if (state is! BudgetLoaded) return const SizedBox.shrink();
              final jars = state.budgets.where((b) => !b.isTotal).toList();
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text('Chưa vào hũ nào', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                      ),
                      CoachMarkButton(id: 'budget_unassigned', steps: _coachSteps),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text('Chi tiêu tháng này của các danh mục chưa thuộc hũ nào.', style: AppText.caption),
                  const SizedBox(height: AppSpacing.lg),
                  if (state.unassigned.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
                      child: Center(child: Text('Mọi khoản chi đã nằm trong hũ.', style: AppText.caption)),
                    )
                  else
                    Flexible(
                      key: _listKey,
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final u in state.unassigned)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(categoryIcon(u.category.icon), color: categoryColor(u.category.color)),
                              title: Text(u.category.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: Text(money.compact(u.amount), style: AppText.caption),
                              trailing: TextButton(
                                onPressed: jars.isEmpty ? null : () => _assign(context, u, jars),
                                child: const Text('Chọn hũ'),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

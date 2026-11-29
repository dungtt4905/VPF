import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import 'coach_mark_store.dart';
import 'coach_mark_tour.dart';

export 'coach_mark_tour.dart' show CoachStep;

/// Thông tin cho nút "?" nằm trong một tab: tab có đang hiển thị không, và phần giới thiệu chung
/// (thanh điều hướng) được ghép vào trước hướng dẫn của tab đầu tiên người dùng thấy.
class CoachMarkScope extends InheritedWidget {
  final bool active;
  final String introId;
  final List<CoachStep> Function() intro;

  const CoachMarkScope({
    super.key,
    required this.active,
    required this.introId,
    required this.intro,
    required super.child,
  });

  static CoachMarkScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CoachMarkScope>();

  @override
  bool updateShouldNotify(CoachMarkScope old) => old.active != active;
}

/// Nút "?" của một màn hình: bấm để xem hướng dẫn của màn đó. Lần đầu màn hình xuất hiện,
/// hướng dẫn tự chạy (trừ khi người dùng đã chọn "Bỏ qua tất cả").
class CoachMarkButton extends StatefulWidget {
  /// Định danh dùng để nhớ hướng dẫn đã xem.
  final String id;

  /// Gọi ngay lúc chạy để lấy các bước theo trạng thái hiện tại của màn hình.
  final List<CoachStep> Function() steps;

  /// Bấm "?" cũng xem lại phần giới thiệu chung của [CoachMarkScope].
  final bool replayIntro;

  /// Thêm bước cuối chỉ vào chính nút này (cho màn đầu tiên người dùng gặp).
  final bool explainButton;

  final Color color;
  final Color? background;

  const CoachMarkButton({
    super.key,
    required this.id,
    required this.steps,
    this.replayIntro = false,
    this.explainButton = false,
    this.color = AppColors.primaryDark,
    this.background = AppColors.primarySoft,
  });

  @override
  State<CoachMarkButton> createState() => _CoachMarkButtonState();
}

class _CoachMarkButtonState extends State<CoachMarkButton> {
  // Chờ màn hình trượt vào và tải dữ liệu xong rồi mới tự chạy.
  static const _autoDelay = Duration(milliseconds: 600);

  final GlobalKey _buttonKey = GlobalKey();
  Timer? _timer;
  CoachMarkScope? _scope;
  ModalRoute<Object?>? _route;

  CoachMarkStore get _store => CoachMarkStore.instance;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Hai phụ thuộc này báo lại khi chuyển tab hoặc khi màn hình trở lại trên cùng.
    _scope = CoachMarkScope.maybeOf(context);
    _route = ModalRoute.of(context);
    _schedule();
  }

  @override
  void didUpdateWidget(CoachMarkButton old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) _schedule();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _schedule() {
    _timer?.cancel();
    if (!_store.shouldAutoRun(widget.id)) return;
    _timer = Timer(_autoDelay, _tryAutoRun);
  }

  void _tryAutoRun() {
    if (!mounted || !_store.shouldAutoRun(widget.id) || isCoachTourRunning) return;
    if (!(_scope?.active ?? true) || !(_route?.isCurrent ?? true)) return;
    final animation = _route?.animation;
    if (animation != null && !animation.isCompleted) {
      _schedule();
      return;
    }
    _run(auto: true);
  }

  Future<void> _run({required bool auto}) async {
    _timer?.cancel();
    final scope = _scope;
    final withIntro = scope != null && (auto ? !_store.isSeen(scope.introId) : widget.replayIntro);
    final steps = [
      if (withIntro) ...scope.intro(),
      ...widget.steps(),
      if (withIntro || widget.explainButton)
        CoachStep(
          target: _buttonKey,
          title: 'Xem lại hướng dẫn',
          description: 'Mỗi màn hình đều có nút "?". Bấm vào đó bất cứ lúc nào để xem lại hướng dẫn của màn đó.',
        ),
    ];
    final first = steps.where((s) => s.isAvailable).firstOrNull?.target;

    final result = await showCoachTour(context, steps, auto: auto);
    if (result == null) return;
    if (result == CoachResult.skipAll) {
      await _store.skipAll();
    } else {
      await _store.markSeen([widget.id, if (withIntro) scope.introId]);
    }

    // Cuộn về đầu hướng dẫn để người dùng không bị bỏ lại ở cuối trang.
    final back = first?.currentContext;
    if (mounted && back != null && back.mounted) {
      await Scrollable.ensureVisible(back, alignment: 0.3, duration: const Duration(milliseconds: 250));
    }
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: _buttonKey,
      onPressed: () => _run(auto: false),
      tooltip: 'Hướng dẫn',
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 36, height: 36),
      style: IconButton.styleFrom(
        backgroundColor: widget.background,
        foregroundColor: widget.color,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: const Icon(Icons.question_mark_rounded, size: 18),
    );
  }
}

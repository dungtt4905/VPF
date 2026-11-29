import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';

/// Một bước hướng dẫn. [target] null thì chỉ hiện thẻ giải thích giữa màn hình.
class CoachStep {
  final GlobalKey? target;
  final String title;
  final String description;

  const CoachStep({this.target, required this.title, required this.description});

  /// Bước dùng được khi không cần mục tiêu, hoặc mục tiêu đang có trên màn hình.
  bool get isAvailable {
    final key = target;
    if (key == null) return true;
    final box = key.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize && !box.size.isEmpty;
  }
}

enum CoachResult { done, closed, skipAll }

bool _running = false;

/// Đang có một lượt hướng dẫn hiển thị hay không.
bool get isCoachTourRunning => _running;

/// Chạy lần lượt các bước, làm tối màn hình và khoét sáng mục tiêu của từng bước.
/// Các bước có mục tiêu không hiển thị (vd. danh sách đang trống) được bỏ qua.
///
/// [auto] = true: lượt tự chạy, nút thoát là "Bỏ qua tất cả". Trả về null nếu không có gì để hiện.
Future<CoachResult?> showCoachTour(BuildContext context, List<CoachStep> steps, {required bool auto}) async {
  if (_running) return null;
  final available = steps.where((s) => s.isAvailable).toList();
  if (available.isEmpty) return null;

  _running = true;
  try {
    // Đóng bàn phím để không che mục tiêu.
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await showGeneralDialog<CoachResult>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: false,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (_, _, _) => _CoachOverlay(steps: available, auto: auto),
    );
    // Nút Back của máy đóng lượt hướng dẫn mà không có kết quả.
    return result ?? CoachResult.closed;
  } finally {
    _running = false;
  }
}

class _CoachOverlay extends StatefulWidget {
  final List<CoachStep> steps;
  final bool auto;

  const _CoachOverlay({required this.steps, required this.auto});

  @override
  State<_CoachOverlay> createState() => _CoachOverlayState();
}

class _CoachOverlayState extends State<_CoachOverlay> with WidgetsBindingObserver {
  int _index = 0;
  Rect? _hole;
  bool _moving = true; // đang cuộn tới mục tiêu: tạm ẩn thẻ và bỏ qua thao tác chạm

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _show(0));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Xoay máy hoặc bàn phím đóng/mở làm mục tiêu dịch chuyển: đo lại sau khi bố cục xong.
  @override
  void didChangeMetrics() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_moving) setState(() => _hole = _measure(_index));
    });
  }

  Future<void> _show(int index) async {
    if (!mounted) return;
    setState(() {
      _index = index;
      _moving = true;
    });
    final target = widget.steps[index].target?.currentContext;
    if (target != null) {
      await Scrollable.ensureVisible(target, alignment: 0.3, duration: const Duration(milliseconds: 250));
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted) return;
    setState(() {
      _hole = _measure(index);
      _moving = false;
    });
  }

  Rect? _measure(int index) {
    final box = widget.steps[index].target?.currentContext?.findRenderObject();
    final self = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize || self is! RenderBox) return null;
    final rect = Rect.fromPoints(
      self.globalToLocal(box.localToGlobal(Offset.zero)),
      self.globalToLocal(box.localToGlobal(box.size.bottomRight(Offset.zero))),
    ).inflate(6);
    final visible = rect.intersect(Offset.zero & self.size);
    return visible.width > 0 && visible.height > 0 ? visible : null;
  }

  bool get _isLast => _index == widget.steps.length - 1;

  void _next() {
    if (_moving) return;
    if (_isLast) {
      _close(CoachResult.done);
    } else {
      _show(_index + 1);
    }
  }

  void _close(CoachResult result) => Navigator.of(context).pop(result);

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _next,
            child: CustomPaint(painter: _SpotlightPainter(_moving ? null : _hole)),
          ),
          if (!_moving)
            CustomSingleChildLayout(
              delegate: _CardLayout(hole: _hole, safe: padding),
              child: _card(widget.steps[_index]),
            ),
        ],
      ),
    );
  }

  // Nút gọn để cả ba nút vừa một hàng trên màn hẹp.
  ButtonStyle _textButton(Color color) => TextButton.styleFrom(
        foregroundColor: color,
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 8),
      );

  Widget _card(CoachStep step) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.card),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 16, offset: const Offset(0, 6))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(step.title,
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.textPrimary)),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Text('${_index + 1}/${widget.steps.length}',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textMuted)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(step.description,
                      style: const TextStyle(fontSize: 14, height: 1.4, color: AppColors.textSecondary)),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            overflowAlignment: OverflowBarAlignment.end,
            children: [
              TextButton(
                onPressed: () => _close(widget.auto ? CoachResult.skipAll : CoachResult.closed),
                style: _textButton(AppColors.textMuted),
                child: Text(widget.auto ? 'Bỏ qua tất cả' : 'Đóng'),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_index > 0)
                    TextButton(
                      onPressed: () => _show(_index - 1),
                      style: _textButton(AppColors.primaryDark),
                      child: const Text('Quay lại'),
                    ),
                  FilledButton(
                    onPressed: _next,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.chip)),
                    ),
                    child: Text(_isLast ? 'Xong' : 'Tiếp'),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Đặt thẻ ngay dưới mục tiêu, không đủ chỗ thì lên trên, vẫn không đủ thì ghim sát đáy.
class _CardLayout extends SingleChildLayoutDelegate {
  final Rect? hole;
  final EdgeInsets safe;

  _CardLayout({required this.hole, required this.safe});

  static const _margin = 16.0;
  static const _gap = 12.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final width = math.max(0.0, math.min(constraints.maxWidth - _margin * 2, 420.0));
    final height = math.max(0.0, constraints.maxHeight - safe.vertical - _margin * 2);
    return BoxConstraints(minWidth: width, maxWidth: width, maxHeight: height);
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final x = (size.width - childSize.width) / 2;
    final h = hole;
    if (h == null) return Offset(x, (size.height - childSize.height) / 2);

    final top = safe.top + _margin;
    final bottom = size.height - safe.bottom - _margin;
    final below = h.bottom + _gap;
    if (below + childSize.height <= bottom) return Offset(x, math.max(below, top));
    final above = h.top - _gap - childSize.height;
    if (above >= top) return Offset(x, math.min(above, bottom - childSize.height));
    return Offset(x, bottom - childSize.height);
  }

  @override
  bool shouldRelayout(_CardLayout old) => old.hole != hole || old.safe != safe;
}

class _SpotlightPainter extends CustomPainter {
  final Rect? hole;

  _SpotlightPainter(this.hole);

  @override
  void paint(Canvas canvas, Size size) {
    final shade = Paint()..color = Colors.black.withValues(alpha: 0.72);
    final h = hole;
    if (h == null) {
      canvas.drawRect(Offset.zero & size, shade);
      return;
    }
    final rrect = RRect.fromRectAndRadius(h, const Radius.circular(AppRadius.md));
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(rrect);
    canvas.drawPath(path, shade);
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_SpotlightPainter old) => old.hole != hole;
}

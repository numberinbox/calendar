import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:numberinbox_calendar/src/calendar_brand.dart';
import 'package:numberinbox_calendar/src/event_pages.dart';

/// Starts something new: Mail's pencil and what it makes. Not [extended], it is
/// the pencil alone.
class CreateButton extends StatelessWidget {
  const CreateButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.extended = true,
  });

  static const height = 60.0;

  final String label;
  final VoidCallback onPressed;
  final bool extended;

  @override
  Widget build(BuildContext context) => FloatingActionButton.extended(
    tooltip: label,
    onPressed: onPressed,
    backgroundColor: Colors.transparent,
    foregroundColor: Colors.white,
    extendedPadding: EdgeInsets.zero,
    extendedTextStyle: Theme.of(context).textTheme.labelLarge
        ?.copyWith(fontSize: 16, fontWeight: FontWeight.w500),
    clipBehavior: Clip.antiAlias,
    shape: const StadiumBorder(),
    // Never wider than the screen, however large the name is set.
    label: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth:
            MediaQuery.sizeOf(context).width - 2 * kFloatingActionButtonMargin,
      ),
      child: Ink(
        height: height,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: const BoxDecoration(
          gradient: NumberInboxCalendarBrand.newEventGradient,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SvgPicture.asset(
              'assets/compose.svg',
              package: 'numberinbox_calendar',
              width: 28,
              height: 28,
            ),
            Flexible(
              // As long as Mail's takes.
              child: AnimatedSize(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeInOut,
                child: extended
                    ? Padding(
                        padding: const EdgeInsetsDirectional.only(start: 10),
                        child: WholeWord(label),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

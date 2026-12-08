import 'package:flutter/rendering.dart' show RenderAbstractViewport, RevealedOffset;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

ThemeData appTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF283593));
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    inputDecorationTheme: const InputDecorationTheme(
      border: OutlineInputBorder(),
      floatingLabelBehavior: FloatingLabelBehavior.auto,
      // Hints and messages under a field wrap rather than end in "…".
      helperMaxLines: 3,
      errorMaxLines: 3,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    cardTheme: CardThemeData(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    listTileTheme: const ListTileThemeData(contentPadding: EdgeInsets.symmetric(horizontal: 16)),
  );
}

/// Joins short facts with " · ". A line only wraps between facts, so
/// "GST 18%" never splits over two lines.
String joinDetails(Iterable<String> parts) =>
    parts.where((p) => p.isNotEmpty).map((p) => p.replaceAll(' ', ' ')).join(' · ');

/// Shows a short message at the bottom of the screen, replacing any other.
void showSnack(BuildContext context, String message, {SnackBarAction? action, Duration? duration}) =>
    snackOn(ScaffoldMessenger.of(context), message, action: action, duration: duration);

/// Same as [showSnack], for use after the calling screen has closed.
void snackOn(
  ScaffoldMessengerState messenger,
  String message, {
  SnackBarAction? action,
  Duration? duration,
}) {
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(
    content: Text(message),
    action: action,
    duration: duration ?? const Duration(seconds: 4),
    // It goes by itself, even with a button such as UNDO. With a screen
    // reader on, one with a button stays until it is used or swiped away.
    persist: action != null && MediaQuery.accessibleNavigationOf(messenger.context),
  ));
}

/// A message belongs to the screen it appeared on. Opening another screen
/// or pop-up, or closing this one, takes it away, so an UNDO never sits over
/// another screen's buttons or acts on a bill that is out of view.
class MessagesStayOnTheirScreen extends NavigatorObserver {
  void _clear() => navigator?.context.findAncestorStateOfType<ScaffoldMessengerState>()?.clearSnackBars();

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _clear();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _clear();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _clear();

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) => _clear();
}

/// Opens [page] on top of this screen. Whatever had the cursor gives it up
/// first, so coming back doesn't bring the keyboard up again.
Future<T?> openPage<T>(BuildContext context, Widget page) {
  FocusManager.instance.primaryFocus?.unfocus();
  return Navigator.push<T>(context, MaterialPageRoute<T>(builder: (_) => page));
}

/// The checks of a form with a Save or Done button.
///
/// Save checks every field. From then on, a field that failed is checked
/// again each time the form rebuilds, so its message goes away as soon as
/// the field is right (and comes back if it goes wrong again). Fields that
/// passed wait for the next Save. A refused Save brings the first field that
/// failed into view, so its message is never out of sight.
///
/// Give each field that can fail [key] and [focus], and show [error] under
/// it. The form must rebuild as its fields change.
class FormChecks {
  /// [fields] lists the fields that can fail, from the top of the form down.
  /// [check] gives the message for each field that is wrong right now.
  FormChecks({required this.fields, required this.check});

  final List<String> fields;
  final Map<String, String> Function() check;

  final _failed = <String>{};
  final _keys = <String, GlobalKey>{};
  final _focus = <String, FocusNode>{};

  GlobalKey key(String field) => _keys.putIfAbsent(field, GlobalKey.new);

  FocusNode focus(String field) => _focus.putIfAbsent(field, FocusNode.new);

  /// The message to show under [field] now, if any.
  String? error(String field) => _failed.contains(field) ? check()[field] : null;

  /// Checks every field, as Save does. Call it inside setState. Returns true
  /// when all are right; otherwise the first wrong field is brought into
  /// view once the messages are on screen.
  bool validate() {
    final errors = check();
    _failed
      ..clear()
      ..addAll(errors.keys);
    if (errors.isEmpty) return true;
    final first = fields.firstWhere(errors.containsKey, orElse: () => errors.keys.first);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(first));
    return false;
  }

  /// Scrolls [field], with its label and message, into view. With the
  /// keyboard open, the cursor moves there too, ready to fix it.
  Future<void> _reveal(String field) async {
    final context = _keys[field]?.currentContext;
    final box = context?.findRenderObject();
    if (context == null || !context.mounted || box is! RenderBox) return;
    final viewport = RenderAbstractViewport.maybeOf(box);
    final position = Scrollable.maybeOf(context)?.position;
    if (viewport != null && position != null) {
      // The label sits on the field's top edge, half above it: keep room
      // for it, and a little below the message.
      final area = Rect.fromLTRB(0, -24, box.size.width, box.size.height + 12);
      // Only as far as needed: up to a field above the screen, or down to
      // one below it. A field already in view stays where it is.
      final target = RevealedOffset.clampOffset(
        leadingEdgeOffset: viewport.getOffsetToReveal(box, 0, rect: area),
        trailingEdgeOffset: viewport.getOffsetToReveal(box, 1, rect: area),
        currentOffset: position.pixels,
      );
      if (target != null) {
        await position.animateTo(
          target.offset.clamp(position.minScrollExtent, position.maxScrollExtent),
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
        );
        if (!context.mounted) return;
      }
    }
    // Moving the cursor while the keyboard is closed would open it over the
    // message just brought into view. (The view's own insets: a Scaffold
    // takes the keyboard out of the MediaQuery its page sees.)
    if (View.of(context).viewInsets.bottom > 0) _focus[field]?.requestFocus();
  }

  void dispose() {
    for (final node in _focus.values) {
      node.dispose();
    }
  }
}

/// Yes/no dialog. Resolves to true only when the confirm button is pressed.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  String? message,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final colors = Theme.of(context).colorScheme;
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(backgroundColor: colors.error, foregroundColor: colors.onError)
              : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actions = const [],
  });

  final IconData icon;
  final String title;
  final String? message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: theme.colorScheme.outline),
            const SizedBox(height: 16),
            Text(title, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
            if (message != null) ...[
              const SizedBox(height: 8),
              Text(
                message!,
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
            ],
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 20),
              Wrap(spacing: 12, runSpacing: 8, alignment: WrapAlignment.center, children: actions),
            ],
          ],
        ),
      ),
    );
  }
}

class SearchField extends StatelessWidget {
  const SearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.autofocus = false,
    this.focusNode,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final bool autofocus;
  final FocusNode? focusNode;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    // Rebuilt as the text changes: the clear button only takes room while
    // there is something to clear, so the hint has the whole width.
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: hint,
          prefixIcon: const Icon(Icons.search),
          isDense: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(28)),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
        ),
      ),
    );
  }
}

/// Bold label above a group of form fields.
class FormSection extends StatelessWidget {
  const FormSection(this.title, {super.key, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
          if (subtitle != null)
            Text(subtitle!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

/// A full-width button pinned above the keyboard at the bottom of a screen.
class BottomActionBar extends StatelessWidget {
  const BottomActionBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 10), child: child),
      ),
    );
  }
}

/// Upper-cases everything typed.
class UpperCaseFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      newValue.copyWith(text: newValue.text.toUpperCase());
}

/// Rejects edits that would make the whole text stop matching [pattern].
class PatternFormatter extends TextInputFormatter {
  PatternFormatter(this.pattern);

  final RegExp pattern;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) =>
      pattern.hasMatch(newValue.text) ? newValue : oldValue;
}

/// Rupees with up to two decimals.
final rupeeInput = PatternFormatter(RegExp(r'^\d{0,9}(\.\d{0,2})?$'));

/// GST percentage with up to two decimals.
final rateInput = PatternFormatter(RegExp(r'^\d{0,2}(\.\d{0,2})?$'));

/// The short code badge shown next to products.
class CodeBadge extends StatelessWidget {
  const CodeBadge(this.code, {super.key, this.width = 78});

  final String code;
  final double width;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      alignment: Alignment.center,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          code,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
            color: colors.onSecondaryContainer,
          ),
        ),
      ),
    );
  }
}

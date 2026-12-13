import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/holiday_calendar.dart';
import '../utils/holiday_text_parser.dart';

/// Ενότητα «Αργίες» των ρυθμίσεων εκκρεμοτήτων: επικόλληση της λίστας ενός
/// έτους από το argies.gr και μόνιμες τοπικές αργίες (π.χ. ο πολιούχος).
///
/// Δεν γράφει τίποτα μόνη της: κάθε αλλαγή επιστρέφει στο πρόχειρο του
/// διαλόγου μέσω [onChanged], και αποθηκεύεται μόνο με την «Αποθήκευση».
class TaskHolidaySettings extends StatefulWidget {
  const TaskHolidaySettings({
    super.key,
    required this.calendar,
    required this.onChanged,
    required this.year,
    required this.onYearChanged,
  });

  final HolidayCalendar calendar;
  final ValueChanged<HolidayCalendar> onChanged;

  /// Το έτος που δείχνει η ενότητα· το κρατά ο διάλογος, ώστε και η ένδειξη
  /// κάτω από τον διακόπτη Σαββατοκύριακων να μιλά για το ίδιο έτος.
  final int year;
  final ValueChanged<int> onYearChanged;

  static final Uri argiesUri = Uri.parse('https://www.argies.gr/');

  @override
  State<TaskHolidaySettings> createState() => _TaskHolidaySettingsState();
}

class _TaskHolidaySettingsState extends State<TaskHolidaySettings> {
  late final TextEditingController _pasteController;
  late final TextEditingController _localController;
  List<String> _unreadPasted = const [];
  List<String> _unreadLocal = const [];

  int get _year => widget.year;

  /// Τα όρια όπου ισχύει ο υπολογισμός του Πάσχα.
  static const _minYear = 1900;
  static const _maxYear = 2099;

  @override
  void initState() {
    super.initState();
    _pasteController = TextEditingController(text: _pastedText(_year));
    _localController = TextEditingController(
      text: HolidayTextParser.format(widget.calendar.local),
    );
  }

  @override
  void dispose() {
    _pasteController.dispose();
    _localController.dispose();
    super.dispose();
  }

  String _pastedText(int year) {
    final list = widget.calendar.pastedByYear[year];
    return list == null ? '' : HolidayTextParser.format(list);
  }

  @override
  void didUpdateWidget(TaskHolidaySettings oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.year != widget.year) {
      _pasteController.text = _pastedText(widget.year);
      _unreadPasted = const [];
    }
  }

  void _onYearChanged(int? year) {
    if (year != null) widget.onYearChanged(year);
  }

  void _onPasteChanged(String text) {
    final parsed = HolidayTextParser.parse(text, year: _year);
    setState(() => _unreadPasted = parsed.unreadLines);
    widget.onChanged(
      widget.calendar.withYear(
        _year,
        parsed.holidays.isEmpty ? null : parsed.holidays,
      ),
    );
  }

  void _onLocalChanged(String text) {
    final parsed = HolidayTextParser.parse(text);
    setState(() => _unreadLocal = parsed.unreadLines);
    widget.onChanged(widget.calendar.withLocal(parsed.holidays));
  }

  Future<void> _openArgies() async {
    try {
      await launchUrl(
        TaskHolidaySettings.argiesUri,
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('Αποτυχία ανοίγματος του argies.gr στον φυλλομετρητή'),
        ),
      );
    }
  }

  Widget _unread(List<String> lines) {
    if (lines.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        'Δεν διαβάστηκαν: ${lines.join(' · ')}',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.error,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pasted = widget.calendar.pastedByYear.containsKey(_year);
    final effective = widget.calendar.holidaysFor(_year);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Οι αργίες είναι πάντα μη εργάσιμες στις προθεσμίες, '
          'όπως και τα Σαββατοκύριακα',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            IconButton(
              icon: const Icon(Icons.chevron_left),
              tooltip: 'Προηγούμενο έτος',
              onPressed: _year > _minYear
                  ? () => _onYearChanged(_year - 1)
                  : null,
            ),
            Text('Έτος $_year', style: theme.textTheme.titleSmall),
            IconButton(
              icon: const Icon(Icons.chevron_right),
              tooltip: 'Επόμενο έτος',
              onPressed: _year < _maxYear
                  ? () => _onYearChanged(_year + 1)
                  : null,
            ),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: _openArgies,
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: const Text(
                    'Άνοιγμα argies.gr',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          ],
        ),
        TextField(
          key: const ValueKey('holidayPasteField'),
          controller: _pasteController,
          onChanged: _onPasteChanged,
          minLines: 3,
          maxLines: 6,
          decoration: InputDecoration(
            labelText: 'Επικόλληση Αργιών του $_year',
            hintText: '* 25/3Ευαγγελισμός της Θεοτόκου',
            border: const OutlineInputBorder(),
          ),
        ),
        _unread(_unreadPasted),
        const SizedBox(height: 6),
        Text(
          pasted
              ? 'Ισχύουν για το $_year (από την επικόλληση):'
              : 'Χωρίς επικόλληση· ισχύουν για το $_year (από υπολογισμό):',
          style: theme.textTheme.labelMedium,
        ),
        Text(
          effective.map((h) => h.label).join(' · '),
          key: const ValueKey('holidayEffectiveList'),
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('holidayLocalField'),
          controller: _localController,
          onChanged: _onLocalChanged,
          minLines: 1,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'Μόνιμες Τοπικές Αργίες (κάθε χρόνο)',
            hintText: '29/6 Πέτρου και Παύλου',
            border: OutlineInputBorder(),
          ),
        ),
        _unread(_unreadLocal),
      ],
    );
  }
}

/// Ένδειξη κάτω από τον διακόπτη «Παράλειψη Σαββατοκύριακων», όταν είναι
/// κλειστός: ποιες μέρες Σαββατοκύριακου παραλείπονται ακόμη, ως αργίες.
class WeekendHolidaysNote extends StatelessWidget {
  const WeekendHolidaysNote({
    super.key,
    required this.calendar,
    required this.year,
  });

  final HolidayCalendar calendar;
  final int year;

  static const _dayNames = {
    DateTime.saturday: 'Σάββατο',
    DateTime.sunday: 'Κυριακή',
  };

  /// Το κείμενο της ένδειξης — καθαρή συνάρτηση, για τα τεστ.
  static String text(HolidayCalendar calendar, int year) {
    final days = calendar.weekendHolidays(year);
    final list = days.isEmpty
        ? 'καμία αργία του $year δεν πέφτει Σαββατοκύριακο'
        : 'παραλείπονται ακόμη, ως αργίες του $year: '
              '${days.map((e) => '${_dayNames[e.date.weekday]} ${e.date.day}/${e.date.month} ${e.holiday.name}'.trim()).join(' · ')}';
    return 'Μόνο για την «Επόμενη Εργάσιμη» — το «+1 Ώρα εντός Ωρών» '
        'παραλείπει πάντα τα Σαββατοκύριακα· $list';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text(calendar, year),
        key: const ValueKey('weekendHolidaysNote'),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

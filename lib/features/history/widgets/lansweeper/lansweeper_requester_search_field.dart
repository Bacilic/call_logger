import 'package:flutter/material.dart';

import '../../../../core/services/lansweeper_requester_directory_search.dart';

/// «Χρέωση σε…»: αναζήτηση αιτούντα για ticket που αλλιώς θα έφευγε χωρίς.
///
/// Εμφανίζεται μόνο όταν δεν υπάρχει αιτών. Μετά την επιλογή, το πεδίο δίνει
/// τη θέση του σε μια ετικέτα με ✕, ώστε η χρέωση να φαίνεται και να
/// αναιρείται. Ποιοι εμφανίζονται και πώς ταιριάζουν το κρίνει η
/// [searchLansweeperRequesterDirectory]· εδώ ζει μόνο η εμφάνιση.
class LansweeperRequesterSearchField extends StatefulWidget {
  const LansweeperRequesterSearchField({
    required this.search,
    required this.selectedUsername,
    required this.onSelected,
    super.key,
  });

  final List<LansweeperDirectoryMatch> Function(String query) search;

  /// Ο αιτών που θα φύγει τώρα· κενό = κανένας.
  final String selectedUsername;

  /// Νέα επιλογή· `''` = αφαίρεση.
  final ValueChanged<String> onSelected;

  @override
  State<LansweeperRequesterSearchField> createState() =>
      _LansweeperRequesterSearchFieldState();
}

class _LansweeperRequesterSearchFieldState
    extends State<LansweeperRequesterSearchField> {
  final TextEditingController _controller = TextEditingController();
  List<LansweeperDirectoryMatch> _results = const [];

  /// Ό,τι διαλέχτηκε εδώ. Η ετικέτα δείχνεται μόνο όσο είναι **αυτός** ο
  /// αιτών: αν ο διάλογος αλλάξει την επιλογή αλλού, η ετικέτα δεν λέει ψέματα.
  LansweeperDirectoryMatch? _picked;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onQueryChanged(String query) {
    setState(() => _results = widget.search(query));
  }

  void _pick(LansweeperDirectoryMatch match) {
    setState(() {
      _picked = match;
      _controller.clear();
      _results = const [];
    });
    widget.onSelected(match.username);
  }

  void _clear() {
    setState(() => _picked = null);
    widget.onSelected('');
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selectedUsername.trim();
    final picked = _picked;
    if (picked != null && picked.username == selected) {
      return Container(
        padding: const EdgeInsets.only(top: 10),
        alignment: AlignmentDirectional.centerStart,
        child: InputChip(
          key: const ValueKey('lansweeper_requester_search_choice'),
          avatar: Icon(
            picked.isPerson ? Icons.person_outline : Icons.groups_outlined,
            size: 18,
          ),
          label: Text('Χρέωση σε: ${picked.displayText}'),
          deleteButtonTooltipMessage: 'Αφαίρεση — το ticket χωρίς αιτούντα',
          onDeleted: _clear,
        ),
      );
    }
    if (selected.isNotEmpty) return const SizedBox.shrink();

    final query = _controller.text.trim();
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('lansweeper_requester_search'),
          controller: _controller,
          onChanged: _onQueryChanged,
          decoration: const InputDecoration(
            labelText: 'Χρέωση σε…',
            hintText: 'Όνομα ή αναγνωριστικό — π.χ. ψαρρ ή psar',
            helperText:
                'Το ticket δεν έχει αιτούντα. Βρείτε υπάλληλο ή κοινό '
                'λογαριασμό τμήματος με αναγνωριστικό Lansweeper.',
            helperMaxLines: 2,
            prefixIcon: Icon(Icons.search),
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        if (query.isNotEmpty && _results.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Text(
              'Κανένας με αναγνωριστικό Lansweeper δεν ταιριάζει.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        for (final match in _results)
          ListTile(
            dense: true,
            visualDensity: VisualDensity.compact,
            leading: Icon(
              match.isPerson ? Icons.person_outline : Icons.groups_outlined,
              size: 18,
            ),
            title: Text(
              match.displayText,
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
            ),
            subtitle: Text(match.username),
            onTap: () => _pick(match),
          ),
      ],
    );
  }
}

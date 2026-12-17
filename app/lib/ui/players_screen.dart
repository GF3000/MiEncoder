import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../core/models.dart';
import 'common.dart';
import 'group_widgets.dart';
import 'player_detail_screen.dart';
import 'player_picker.dart';

class PlayersScreen extends StatefulWidget {
  final AppController c;
  const PlayersScreen({super.key, required this.c});

  @override
  State<PlayersScreen> createState() => _PlayersScreenState();
}

class _PlayersScreenState extends State<PlayersScreen> {
  final query = TextEditingController();

  /// Filtro por grupo (ver [GroupPills]). Al escribir se busca entre todos.
  String? filter;

  /// Deportistas marcados (se empieza con una pulsación larga).
  Set<String> picked = {};

  AppController get c => widget.c;

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  void _toggle(String id) => setState(() {
    picked = picked.contains(id) ? ({...picked}..remove(id)) : {...picked, id};
  });

  void _clearPicked() => setState(() => picked = {});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final f = validFilter(c, filter);
        final group = c.groupById(f);
        final q = searchKey(query.text.trim());
        final base = q.isEmpty
            ? filterByGroup(c, c.players, f)
            : c.players.where((p) => searchKey(p.name).contains(q));
        final list = [...base]
          ..sort((a, b) {
            if (a.archived != b.archived) return a.archived ? 1 : -1;
            return searchKey(a.name).compareTo(searchKey(b.name));
          });
        final sel = {
          for (final p in c.players)
            if (picked.contains(p.id)) p.id,
        };
        final setCount = <String, int>{};
        for (final s in c.sets) {
          if (s.playerId case final id?) {
            setCount[id] = (setCount[id] ?? 0) + 1;
          }
        }

        return PopScope(
          canPop: sel.isEmpty,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _clearPicked();
          },
          child: Scaffold(
            appBar: sel.isEmpty
                ? AppBar(title: const Text('Jugadores'))
                : _selectionBar(context, sel, list),
            floatingActionButton: sel.isNotEmpty
                ? null
                : FloatingActionButton.extended(
                    // Con un grupo filtrado, el nuevo ya lo lleva marcado.
                    onPressed: () =>
                        showPlayerEditor(context, c, initialGroupId: group?.id),
                    icon: const Icon(Icons.person_add),
                    label: const Text('Añadir'),
                  ),
            body: c.players.isEmpty
                ? const _Hint(
                    'Añade a tus jugadores. Un nombre corto o el dorsal es suficiente: '
                    'aparecerán como botones en la pantalla En vivo.',
                  )
                : Column(
                    children: [
                      if (c.players.length > 8) _search(),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                        child: GroupPills(
                          c: c,
                          selected: f,
                          onSelect: (v) => setState(() {
                            filter = v;
                            query.clear();
                          }),
                          trailing: Pill(
                            key: const Key('group-new'),
                            label: 'Nuevo grupo',
                            icon: Icons.add,
                            dashed: true,
                            onTap: () => _newGroup(context),
                          ),
                        ),
                      ),
                      if (group != null) _groupHeader(context, group),
                      Expanded(
                        child: list.isEmpty
                            ? _Hint(
                                q.isNotEmpty
                                    ? 'Nadie se llama «${query.text.trim()}»'
                                    : group != null
                                    ? 'Este grupo está vacío. Pulsa «Editar grupo» '
                                          'para añadir deportistas.'
                                    : 'Todos tienen grupo.',
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.only(bottom: 96),
                                itemCount: list.length,
                                itemBuilder: (context, i) => _tile(
                                  context,
                                  list[i],
                                  setCount[list[i].id] ?? 0,
                                  sel,
                                ),
                              ),
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------- piezas

  Widget _search() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
    child: TextField(
      key: const Key('players-search'),
      controller: query,
      decoration: InputDecoration(
        hintText: 'Buscar entre ${c.players.length}',
        prefixIcon: const Icon(Icons.search),
        suffixIcon: query.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Borrar búsqueda',
                icon: const Icon(Icons.close),
                onPressed: () => setState(query.clear),
              ),
        isDense: true,
        border: const OutlineInputBorder(),
      ),
      onChanged: (_) => setState(() => filter = null),
    ),
  );

  AppBar _selectionBar(
    BuildContext context,
    Set<String> sel,
    List<Player> visible,
  ) {
    final players = [for (final id in sel) c.playerById(id)!];
    final restore = players.every((p) => p.archived);
    return AppBar(
      backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
      leading: IconButton(
        tooltip: 'Cancelar selección',
        icon: const Icon(Icons.close),
        onPressed: _clearPicked,
      ),
      title: Text('${sel.length}'),
      actions: [
        IconButton(
          tooltip: 'Seleccionar todos',
          icon: const Icon(Icons.select_all),
          onPressed: () =>
              setState(() => picked = {...sel, for (final p in visible) p.id}),
        ),
        IconButton(
          tooltip: restore ? 'Recuperar' : 'Archivar',
          icon: Icon(restore ? Icons.unarchive : Icons.archive_outlined),
          onPressed: () async {
            _clearPicked();
            for (final p in players) {
              if (p.archived == restore) {
                await c.updatePlayer(p.copyWith(archived: !restore));
              }
            }
          },
        ),
        TextButton.icon(
          key: const Key('players-assign'),
          icon: const Icon(Icons.group_add),
          label: const Text('Grupos'),
          onPressed: () async {
            await showAssignGroupsSheet(context, c, sel);
            if (mounted) _clearPicked();
          },
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  Widget _groupHeader(BuildContext context, PlayerGroup g) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(
      children: [
        Expanded(
          child: Text(
            g.name,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        TextButton.icon(
          key: const Key('group-edit'),
          icon: const Icon(Icons.edit_outlined, size: 18),
          label: const Text('Editar grupo'),
          onPressed: () => showGroupEditor(context, c, g.id),
        ),
      ],
    ),
  );

  Widget _tile(BuildContext context, Player p, int nSets, Set<String> sel) {
    final selecting = sel.isNotEmpty;
    final marked = sel.contains(p.id);
    return ListTile(
      key: Key('player-${p.id}'),
      selected: marked,
      leading: Icon(
        selecting
            ? (marked ? Icons.check_circle : Icons.radio_button_unchecked)
            : (p.archived ? Icons.archive_outlined : Icons.person),
      ),
      title: Text(
        p.name,
        style: TextStyle(color: p.archived ? Colors.white38 : null),
      ),
      subtitle: Text(
        ['$nSets series', for (final g in c.groupsOf(p.id)) g.name].join(' · '),
      ),
      onLongPress: () => _toggle(p.id),
      onTap: selecting
          ? () => _toggle(p.id)
          : () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => PlayerDetailScreen(c: c, playerId: p.id),
              ),
            ),
      trailing: selecting ? null : _menu(context, p),
    );
  }

  Widget _menu(BuildContext context, Player p) => PopupMenuButton<String>(
    onSelected: (v) async {
      switch (v) {
        case 'edit':
          await showPlayerEditor(context, c, player: p);
        case 'archive':
          await c.updatePlayer(p.copyWith(archived: !p.archived));
        case 'delete':
          await _deletePlayer(context, p);
      }
    },
    itemBuilder: (_) => [
      const PopupMenuItem(value: 'edit', child: Text('Editar')),
      PopupMenuItem(
        value: 'archive',
        child: Text(p.archived ? 'Recuperar' : 'Archivar'),
      ),
      const PopupMenuItem(
        value: 'delete',
        child: Text('Borrar', style: TextStyle(color: Colors.redAccent)),
      ),
    ],
  );

  // --------------------------------------------------------------- acciones

  Future<void> _newGroup(BuildContext context) async {
    final g = await askNewGroup(context, c);
    if (g == null || !context.mounted) return;
    setState(() {
      filter = g.id;
      query.clear();
    });
    await showAddToGroupSheet(context, c, g.id);
  }

  Future<void> _deletePlayer(BuildContext context, Player p) async {
    final n = c.setsOfPlayer(p.id);
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Borrar a ${p.name}?'),
        content: Text(
          n == 0
              ? 'No tiene series registradas.'
              : 'Tiene $n series. Puedes conservarlas '
                    'como "Sin asignar" o borrarlas también. '
                    'No se puede deshacer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          if (n > 0)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'all'),
              style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
              child: const Text('Borrar series'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'keep'),
            child: Text(n > 0 ? 'Conservar series' : 'Borrar'),
          ),
        ],
      ),
    );
    if (choice != null) {
      await c.deletePlayer(p.id, deleteData: choice == 'all');
    }
  }
}

class _Hint extends StatelessWidget {
  final String text;
  const _Hint(this.text);

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}

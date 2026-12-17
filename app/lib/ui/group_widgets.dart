import 'package:flutter/material.dart';

import '../app_controller.dart';
import '../core/models.dart';
import 'common.dart';
import 'player_picker.dart';

/// Filtro "Sin grupo". Los demás valores son ids de grupo; null = todos.
const kNoGroupFilter = '_sin_grupo';

/// [filter], o null si ya no existe (p. ej. se borró el grupo en otra tablet).
String? validFilter(AppController c, String? filter) =>
    c.groups.isEmpty ||
        (filter != kNoGroupFilter && c.groupById(filter) == null)
    ? null
    : filter;

/// Los de [players] que pasan el filtro por grupo.
List<Player> filterByGroup(
  AppController c,
  List<Player> players,
  String? filter,
) {
  if (filter == null) return players;
  if (filter == kNoGroupFilter) {
    final grouped = {for (final g in c.groups) ...g.playerIds};
    return players.where((p) => !grouped.contains(p.id)).toList();
  }
  final ids = c.groupById(filter)?.playerIds.toSet() ?? const <String>{};
  return players.where((p) => ids.contains(p.id)).toList();
}

/// Fila de filtros: Todos · Cadete · Porteros · Sin grupo.
class GroupPills extends StatelessWidget {
  final AppController c;
  final String? selected;
  final ValueChanged<String?> onSelect;

  /// Última pastilla (p. ej. crear un grupo).
  final Widget? trailing;

  const GroupPills({
    super.key,
    required this.c,
    required this.selected,
    required this.onSelect,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final all = c.activePlayers;
    final loose = filterByGroup(c, all, kNoGroupFilter).length;
    Pill pill(String? value, String label, int n) => Pill(
      key: Key('group-${value ?? 'all'}'),
      label: '$label · $n',
      selected: selected == value,
      onTap: () => onSelect(value),
    );
    return PillRow(
      children: [
        pill(null, 'Todos', all.length),
        for (final g in c.sortedGroups)
          pill(g.id, g.name, filterByGroup(c, all, g.id).length),
        if (c.groups.isNotEmpty && (loose > 0 || selected == kNoGroupFilter))
          pill(kNoGroupFilter, 'Sin grupo', loose),
        ?trailing,
      ],
    );
  }
}

/// Pide un nombre y crea el grupo. null si se cancela.
Future<PlayerGroup?> askNewGroup(BuildContext context, AppController c) async {
  final name = await askText(
    context,
    title: 'Nuevo grupo',
    hint: 'Cadete, Porteros…',
  );
  if (name == null || name.trim().isEmpty) return null;
  return c.addGroup(name);
}

/// Crear un deportista (sin [player]) o editarlo: nombre y grupos.
/// [initialGroupId]: grupo ya marcado al crear.
Future<void> showPlayerEditor(
  BuildContext context,
  AppController c, {
  Player? player,
  String? initialGroupId,
}) async {
  final name = TextEditingController(text: player?.name ?? '');
  final chosen = {
    ?initialGroupId,
    if (player != null)
      for (final g in c.groupsOf(player.id)) g.id,
  };
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialog) {
        void accept() {
          if (name.text.trim().isNotEmpty) Navigator.pop(ctx, true);
        }

        return AlertDialog(
          scrollable: true,
          title: Text(player == null ? 'Nuevo jugador' : 'Editar jugador'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const Key('player-name'),
                controller: name,
                autofocus: player == null,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(hintText: 'Nombre o dorsal'),
                onSubmitted: (_) => accept(),
              ),
              const SizedBox(height: 20),
              const Text('Grupos', style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final g in c.sortedGroups)
                    Pill(
                      key: Key('player-group-${g.id}'),
                      label: g.name,
                      icon: chosen.contains(g.id) ? Icons.check : null,
                      selected: chosen.contains(g.id),
                      onTap: () => setDialog(
                        () => chosen.contains(g.id)
                            ? chosen.remove(g.id)
                            : chosen.add(g.id),
                      ),
                    ),
                  Pill(
                    key: const Key('player-group-new'),
                    label: 'Nuevo grupo',
                    icon: Icons.add,
                    dashed: true,
                    onTap: () async {
                      final g = await askNewGroup(ctx, c);
                      if (g != null && ctx.mounted) {
                        setDialog(() => chosen.add(g.id));
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: accept,
              child: Text(player == null ? 'Añadir' : 'Guardar'),
            ),
          ],
        );
      },
    ),
  );
  if (ok != true) return;
  final String id;
  if (player == null) {
    id = (await c.addPlayer(name.text)).id;
  } else {
    id = player.id;
    // Releer: pudo cambiar (sincronización) con el diálogo abierto.
    final now = c.playerById(id);
    if (now == null) return;
    if (now.name != name.text.trim()) {
      await c.updatePlayer(now.copyWith(name: name.text.trim()));
    }
  }
  await c.setInGroups(
    [id],
    {for (final g in c.groups) g.id: chosen.contains(g.id)},
  );
}

Future<T?> _sheet<T>(BuildContext context, Widget child) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.8,
            ),
            child: child,
          ),
        ),
      ),
    );

/// En qué grupos están [playerIds]. La casilla a medias significa que solo
/// están algunos.
Future<void> showAssignGroupsSheet(
  BuildContext context,
  AppController c,
  Set<String> playerIds,
) => _sheet(
  context,
  ListenableBuilder(
    listenable: c,
    builder: (ctx, _) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _SheetTitle('Grupos de ${_people(playerIds.length)}'),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final g in c.sortedGroups)
                () {
                  final n = playerIds.where(g.playerIds.contains).length;
                  final full = n == playerIds.length;
                  return CheckboxListTile(
                    key: Key('assign-${g.id}'),
                    tristate: true,
                    value: n == 0 ? false : (full ? true : null),
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(g.name),
                    onChanged: (_) => c.setInGroups(playerIds, {g.id: !full}),
                  );
                }(),
              ListTile(
                key: const Key('assign-new'),
                leading: const Icon(Icons.add),
                title: const Text('Nuevo grupo'),
                onTap: () async {
                  final g = await askNewGroup(ctx, c);
                  if (g != null) await c.setInGroups(playerIds, {g.id: true});
                },
              ),
            ],
          ),
        ),
        _BottomButton('Listo', onPressed: () => Navigator.pop(ctx)),
      ],
    ),
  ),
);

String _people(int n) => n == 1 ? '1 deportista' : '$n deportistas';

/// Editar un grupo: nombre, quién está, añadir a varios de golpe y borrarlo.
Future<void> showGroupEditor(
  BuildContext context,
  AppController c,
  String groupId,
) => _sheet(
  context,
  ListenableBuilder(
    listenable: c,
    builder: (ctx, _) {
      final g = c.groupById(groupId);
      if (g == null) {
        return const Padding(
          padding: EdgeInsets.all(32),
          child: Text('Este grupo ya no existe.'),
        );
      }
      final members = c.groupPlayers(groupId);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            key: const Key('group-rename'),
            title: Text(
              g.name,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            subtitle: Text(_people(members.length)),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => _renameGroup(ctx, c, g),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                key: const Key('group-add-players'),
                icon: const Icon(Icons.group_add),
                label: const Text('Añadir deportistas'),
                onPressed: () => showAddToGroupSheet(ctx, c, groupId),
              ),
            ),
          ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: members.length,
              itemBuilder: (_, i) => ListTile(
                title: Text(members[i].name),
                trailing: IconButton(
                  key: Key('group-remove-${members[i].id}'),
                  tooltip: 'Quitar del grupo',
                  icon: const Icon(Icons.close),
                  onPressed: () =>
                      c.setInGroups([members[i].id], {groupId: false}),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Row(
              children: [
                TextButton(
                  key: const Key('group-delete'),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                  ),
                  onPressed: () async {
                    if (await _confirmDeleteGroup(ctx, g) != true) return;
                    if (ctx.mounted) Navigator.pop(ctx);
                    await c.deleteGroup(g.id);
                  },
                  child: const Text('Borrar grupo'),
                ),
                const Spacer(),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Listo'),
                ),
              ],
            ),
          ),
        ],
      );
    },
  ),
);

Future<void> _renameGroup(
  BuildContext context,
  AppController c,
  PlayerGroup g,
) async {
  final n = await askText(context, title: 'Renombrar grupo', initial: g.name);
  if (n == null || n.trim().isEmpty) return;
  if (await c.renameGroup(g.id, n) || !context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      content: Text('Ya hay un grupo «${n.trim()}».'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Aceptar'),
        ),
      ],
    ),
  );
}

Future<bool?> _confirmDeleteGroup(BuildContext context, PlayerGroup g) =>
    showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Borrar el grupo ${g.name}?'),
        content: const Text(
          'Solo se borra el grupo: los deportistas y sus series se conservan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Borrar'),
          ),
        ],
      ),
    );

/// Tocar a varios deportistas que no están en el grupo y añadirlos de golpe.
Future<void> showAddToGroupSheet(
  BuildContext context,
  AppController c,
  String groupId,
) async {
  final ids = await _sheet<Set<String>>(
    context,
    _AddToGroup(c: c, groupId: groupId),
  );
  if (ids != null) await c.setInGroups(ids, {groupId: true});
}

class _AddToGroup extends StatefulWidget {
  final AppController c;
  final String groupId;
  const _AddToGroup({required this.c, required this.groupId});

  @override
  State<_AddToGroup> createState() => _AddToGroupState();
}

class _AddToGroupState extends State<_AddToGroup> {
  String query = '';
  final picked = <String>{};

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final g = c.groupById(widget.groupId);
    final inside = g?.playerIds.toSet() ?? const <String>{};
    final out = c.activePlayers.where((p) => !inside.contains(p.id)).toList();
    final q = searchKey(query.trim());
    final list = out.where((p) => searchKey(p.name).contains(q)).toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(child: _SheetTitle('Añadir a ${g?.name ?? 'grupo'}')),
            if (list.isNotEmpty)
              TextButton(
                key: const Key('add-select-all'),
                onPressed: () =>
                    setState(() => picked.addAll(list.map((p) => p.id))),
                child: const Text('Marcar todos'),
              ),
            const SizedBox(width: 8),
          ],
        ),
        if (out.length > 8)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: TextField(
              key: const Key('add-search'),
              decoration: InputDecoration(
                hintText: 'Buscar entre ${out.length}',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                border: const OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => query = v),
            ),
          ),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              out.isEmpty
                  ? 'Ya están todos en el grupo.'
                  : 'Nadie se llama «${query.trim()}»',
            ),
          ),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: list.length,
            itemBuilder: (_, i) {
              final p = list[i];
              final groups = c.groupsOf(p.id);
              return CheckboxListTile(
                key: Key('add-${p.id}'),
                value: picked.contains(p.id),
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(p.name),
                subtitle: groups.isEmpty
                    ? null
                    : Text(groups.map((g) => g.name).join(' · ')),
                onChanged: (v) => setState(
                  () => v == true ? picked.add(p.id) : picked.remove(p.id),
                ),
              );
            },
          ),
        ),
        _BottomButton(
          picked.isEmpty
              ? 'Toca a quien quieras añadir'
              : 'Añadir a ${_people(picked.length)}',
          key: const Key('add-confirm'),
          onPressed: picked.isEmpty
              ? null
              : () => Navigator.pop(context, picked),
        ),
      ],
    );
  }
}

class _SheetTitle extends StatelessWidget {
  final String text;
  const _SheetTitle(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(text, style: Theme.of(context).textTheme.titleMedium),
    ),
  );
}

class _BottomButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  const _BottomButton(this.label, {super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
    child: SizedBox(
      width: double.infinity,
      child: FilledButton(onPressed: onPressed, child: Text(label)),
    ),
  );
}

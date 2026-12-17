import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/updates.dart';

/// Avisa de una versión nueva y ofrece descargarla.
Future<void> showUpdateDialog(
  BuildContext context,
  AppUpdate update,
  String installed,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Nueva versión disponible'),
      content: Text(
        'Tienes la $installed y ya está la ${update.version}.\n\n'
        'Se descargará en el navegador. Cuando termine, abre el archivo para '
        'instalarla encima, sin desinstalar la app: tus datos se conservan.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Ahora no'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Descargar'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  var opened = false;
  try {
    opened = await launchUrl(
      Uri.parse(update.url),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {}
  if (!opened && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('No se pudo abrir el navegador')),
    );
  }
}

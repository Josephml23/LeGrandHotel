import 'package:flutter/material.dart';

import '../../core/module.dart';
import 'mis_reservas_screen.dart';
import 'perfil_screen.dart';
import 'reservar_screen.dart';

/// Pestañas del cliente (rol client, entra con Google): reservar, ver sus reservas y su perfil.
final reservarTab = AppTab(
  id: 'reservar',
  label: 'Reservar',
  icon: Icons.search,
  builder: (_) => const ReservarScreen(),
);

final misReservasTab = AppTab(
  id: 'mis-reservas',
  label: 'Mis reservas',
  icon: Icons.event_note_outlined,
  selectedIcon: Icons.event_note,
  builder: (_) => const MisReservasScreen(),
);

final perfilTab = AppTab(
  id: 'perfil',
  label: 'Mi perfil',
  icon: Icons.badge_outlined,
  selectedIcon: Icons.badge,
  builder: (_) => const PerfilScreen(),
);

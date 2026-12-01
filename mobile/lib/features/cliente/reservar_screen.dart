import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/theme.dart';

String ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// El cliente elige fechas y personas, ve los tipos de habitación libres con su total y reserva.
class ReservarScreen extends ConsumerStatefulWidget {
  const ReservarScreen({super.key});

  @override
  ConsumerState<ReservarScreen> createState() => _ReservarScreenState();
}

class _ReservarScreenState extends ConsumerState<ReservarScreen> {
  DateTime _from = DateTime.now().add(const Duration(days: 1));
  DateTime _to = DateTime.now().add(const Duration(days: 2));
  int _guests = 1;
  bool _loading = false;
  bool _searched = false;
  String? _error;
  List<Map<String, dynamic>> _types = [];
  int? _booking;

  ApiClient get _api => ref.read(apiClientProvider);

  Future<void> _pick(bool isFrom) async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: isFrom ? _from : _to,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (d == null) return;
    setState(() {
      if (isFrom) {
        _from = d;
        if (!_to.isAfter(_from)) _to = _from.add(const Duration(days: 1));
      } else {
        _to = d.isAfter(_from) ? d : _from.add(const Duration(days: 1));
      }
    });
  }

  Future<void> _buscar() async {
    setState(() {
      _loading = true;
      _error = null;
      _searched = true;
    });
    try {
      final res = await _api.getList('/portal/room-types',
          params: {'from': ymd(_from), 'to': ymd(_to), 'guests': _guests, 'per_page': 50});
      setState(() => _types = res.data);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _reservar(Map<String, dynamic> type) async {
    setState(() => _booking = type['id'] as int);
    try {
      await _api.send('post', '/portal/reservations', body: {
        'room_type_id': type['id'],
        'check_in': ymd(_from),
        'check_out': ymd(_to),
        'guests': _guests,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('¡Reserva creada! La ves en «Mis reservas».')),
      );
      await _buscar();
    } on ApiException catch (e) {
      if (!mounted) return;
      final msg = e.code == 'PROFILE_INCOMPLETE'
          ? 'Completa tu nombre, DNI y celular en «Mi perfil» antes de reservar.'
          : e.message;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } finally {
      if (mounted) setState(() => _booking = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Reservar')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Expanded(child: _DateField(label: 'Llegada', value: ymd(_from), onTap: () => _pick(true))),
          const SizedBox(width: 12),
          Expanded(child: _DateField(label: 'Salida', value: ymd(_to), onTap: () => _pick(false))),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Text('Personas', style: TextStyle(color: t.muted)),
          const Spacer(),
          IconButton(onPressed: _guests > 1 ? () => setState(() => _guests--) : null, icon: const Icon(Icons.remove_circle_outline)),
          Text('$_guests', style: Theme.of(context).textTheme.titleMedium),
          IconButton(onPressed: _guests < 20 ? () => setState(() => _guests++) : null, icon: const Icon(Icons.add_circle_outline)),
        ]),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: _loading ? null : _buscar,
          icon: const Icon(Icons.search),
          label: Text(_loading ? 'Buscando…' : 'Buscar disponibilidad'),
        ),
        const SizedBox(height: 16),
        if (_error != null) Text(_error!, style: TextStyle(color: t.negative)),
        for (final type in _types) _TypeCard(type: type, booking: _booking == type['id'], onReservar: () => _reservar(type)),
        if (_searched && !_loading && _types.isEmpty && _error == null)
          Padding(padding: const EdgeInsets.only(top: 24), child: Text('No hay habitaciones para esas fechas y personas.', textAlign: TextAlign.center, style: TextStyle(color: t.muted))),
        if (!_searched)
          Padding(padding: const EdgeInsets.only(top: 24), child: Text('Elige fechas y pulsa «Buscar disponibilidad».', textAlign: TextAlign.center, style: TextStyle(color: t.muted))),
      ]),
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({required this.label, required this.value, required this.onTap});
  final String label, value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(radiusControl),
      child: InputDecorator(
        decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18)),
        child: Text(value, style: TextStyle(color: t.text)),
      ),
    );
  }
}

class _TypeCard extends StatelessWidget {
  const _TypeCard({required this.type, required this.booking, required this.onReservar});
  final Map<String, dynamic> type;
  final bool booking;
  final VoidCallback onReservar;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final libres = (type['available_rooms'] as num?)?.toInt() ?? 0;
    final amenities = (type['amenities'] as List?)?.map((e) => '$e').toList() ?? const [];
    final nights = (type['nights'] as num?)?.toInt() ?? 1;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('${type['name']}', style: Theme.of(context).textTheme.titleMedium)),
            Text('S/ ${type['price_per_night']}/noche', style: TextStyle(color: t.muted)),
          ]),
          if (amenities.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [for (final a in amenities) Chip(label: Text(a), visualDensity: VisualDensity.compact, backgroundColor: t.accentTint, side: BorderSide.none)]),
          ],
          const SizedBox(height: 10),
          Row(children: [
            Text('$libres libres · $nights noche(s)', style: TextStyle(color: t.muted, fontSize: 13)),
            const Spacer(),
            Text('Total S/ ${type['total']}', style: Theme.of(context).textTheme.titleMedium?.copyWith(color: t.accentInk)),
          ]),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: (libres <= 0 || booking) ? null : onReservar,
              child: Text(booking ? 'Reservando…' : libres <= 0 ? 'Sin disponibilidad' : 'Reservar'),
            ),
          ),
        ]),
      ),
    );
  }
}

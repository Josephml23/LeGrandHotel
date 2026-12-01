import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/theme.dart';

/// Reservas del cliente, con su estado y total; puede cancelar las que aún no empiezan.
class MisReservasScreen extends ConsumerStatefulWidget {
  const MisReservasScreen({super.key});

  @override
  ConsumerState<MisReservasScreen> createState() => _MisReservasScreenState();
}

const _estados = {
  'pending': 'Por confirmar',
  'confirmed': 'Confirmada',
  'checked_in': 'Hospedado',
  'completed': 'Finalizada',
  'cancelled': 'Cancelada',
};

class _MisReservasScreenState extends ConsumerState<MisReservasScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _items = [];
  int? _cancelando;

  ApiClient get _api => ref.read(apiClientProvider);

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await _api.getList('/portal/reservations', params: {'per_page': 50});
      setState(() => _items = res.data);
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _cancelar(Map<String, dynamic> r) async {
    setState(() => _cancelando = r['id'] as int);
    try {
      await _api.send('post', '/portal/reservations/${r['id']}/cancel');
      await _cargar();
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _cancelando = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Mis reservas'), actions: [IconButton(onPressed: _loading ? null : _cargar, icon: const Icon(Icons.refresh))]),
      body: RefreshIndicator(
        onRefresh: _cargar,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: t.negative)))])
                : _items.isEmpty
                    ? ListView(children: [Padding(padding: const EdgeInsets.all(40), child: Text('Aún no tienes reservas. Crea una en «Reservar».', textAlign: TextAlign.center, style: TextStyle(color: t.muted)))])
                    : ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: _items.length,
                        itemBuilder: (_, i) => _ReservaCard(
                          r: _items[i],
                          cancelando: _cancelando == _items[i]['id'],
                          onCancel: () => _cancelar(_items[i]),
                        ),
                      ),
      ),
    );
  }
}

class _ReservaCard extends StatelessWidget {
  const _ReservaCard({required this.r, required this.cancelando, required this.onCancel});
  final Map<String, dynamic> r;
  final bool cancelando;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final estado = '${r['status']}';
    final tipo = (r['room'] is Map && (r['room']['room_type'] is Map)) ? '${r['room']['room_type']['name']}' : 'Habitación';
    final cancelable = (estado == 'confirmed' || estado == 'pending');
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(tipo, style: Theme.of(context).textTheme.titleMedium)),
            Chip(label: Text(_estados[estado] ?? estado), visualDensity: VisualDensity.compact, backgroundColor: t.accentTint, side: BorderSide.none),
          ]),
          const SizedBox(height: 6),
          Text('Del ${r['check_in']} al ${r['check_out']}', style: TextStyle(color: t.muted)),
          const SizedBox(height: 4),
          Text('Total S/ ${r['total']}', style: TextStyle(color: t.accentInk)),
          if (cancelable) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton(
                onPressed: cancelando ? null : onCancel,
                child: Text(cancelando ? 'Cancelando…' : 'Cancelar'),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

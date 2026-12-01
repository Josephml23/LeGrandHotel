import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/theme.dart';

/// Datos del cliente: nombre, DNI y celular (hacen falta para reservar). El correo viene de Google.
class PerfilScreen extends ConsumerStatefulWidget {
  const PerfilScreen({super.key});

  @override
  ConsumerState<PerfilScreen> createState() => _PerfilScreenState();
}

class _PerfilScreenState extends ConsumerState<PerfilScreen> {
  final _name = TextEditingController();
  final _dni = TextEditingController();
  final _phone = TextEditingController();
  bool _busy = false;
  String? _dniError, _phoneError, _nameError;

  @override
  void initState() {
    super.initState();
    _name.text = ref.read(authProvider).user?.name ?? '';
  }

  @override
  void dispose() {
    _name.dispose();
    _dni.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    setState(() {
      _busy = true;
      _nameError = _dniError = _phoneError = null;
    });
    try {
      await ref.read(apiClientProvider).send('put', '/portal/profile', body: {
        'full_name': _name.text.trim(),
        if (_dni.text.trim().isNotEmpty) 'document_number': _dni.text.trim(),
        if (_phone.text.trim().isNotEmpty) 'phone': _phone.text.trim(),
      });
      await ref.read(authProvider.notifier).refreshUser();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Datos guardados. Ya puedes reservar.')));
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _nameError = e.field('full_name');
        _dniError = e.field('document_number');
        _phoneError = e.field('phone');
      });
      if (_nameError == null && _dniError == null && _phoneError == null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Tokens.of(context);
    final email = ref.watch(authProvider).user?.email ?? '';
    return Scaffold(
      appBar: AppBar(title: const Text('Mi perfil')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('Correo (de Google): $email', style: TextStyle(color: t.muted)),
        const SizedBox(height: 16),
        TextField(
          controller: _name,
          decoration: InputDecoration(labelText: 'Nombre completo', errorText: _nameError, helperText: 'Obligatorio'),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _dni,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(8)],
          decoration: InputDecoration(labelText: 'DNI', errorText: _dniError, helperText: '8 dígitos'),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)],
          decoration: InputDecoration(labelText: 'Celular', errorText: _phoneError, helperText: '9 dígitos, empieza con 9'),
        ),
        const SizedBox(height: 20),
        FilledButton(onPressed: _busy ? null : _guardar, child: Text(_busy ? 'Guardando…' : 'Guardar')),
        const SizedBox(height: 12),
        Text('El DNI y el celular hacen falta para poder reservar.', style: TextStyle(color: t.muted, fontSize: 12)),
      ]),
    );
  }
}

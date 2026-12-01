import 'package:flutter/material.dart';

import '../config/validaciones.dart';
import '../models/tienda.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../services/biometria_service.dart';
import '../services/tienda_service.dart';
import '../theme.dart';

/// Perfil editable (igual que en la web): datos, dirección de envío, contraseña y huella.
class EditarPerfilScreen extends StatefulWidget {
  const EditarPerfilScreen({super.key});

  @override
  State<EditarPerfilScreen> createState() => _EditarPerfilScreenState();
}

class _EditarPerfilScreenState extends State<EditarPerfilScreen> {
  final _auth = AuthService.instancia;
  final _tienda = TiendaService();

  // Datos
  final _formDatos = GlobalKey<FormState>();
  late final _nombre = TextEditingController(text: _auth.usuario?.nombre ?? '');
  late final _correo = TextEditingController(text: _auth.usuario?.email ?? '');
  bool _guardandoDatos = false;

  // Dirección
  final _formDir = GlobalKey<FormState>();
  final _calle = TextEditingController();
  final _numExt = TextEditingController();
  final _numInt = TextEditingController();
  final _colonia = TextEditingController();
  final _ciudad = TextEditingController();
  final _estado = TextEditingController();
  final _cp = TextEditingController();
  bool _guardandoDir = false;

  // Contraseña
  final _formPass = GlobalKey<FormState>();
  final _actual = TextEditingController();
  final _nueva = TextEditingController();
  final _confirmar = TextEditingController();
  bool _guardandoPass = false;

  // Huella
  bool _huellaDisponible = false;

  @override
  void initState() {
    super.initState();
    _nueva.addListener(() => setState(() {}));
    _cargarDireccion();
    BiometriaService.instancia.disponible().then((v) {
      if (mounted) setState(() => _huellaDisponible = v);
    });
  }

  @override
  void dispose() {
    for (final c in [_nombre, _correo, _calle, _numExt, _numInt, _colonia, _ciudad, _estado, _cp, _actual, _nueva, _confirmar]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _cargarDireccion() async {
    try {
      final d = await _tienda.miDireccion();
      if (d == null || !mounted) return;
      setState(() {
        _calle.text = d.calle;
        _numExt.text = d.numeroExt;
        _numInt.text = d.numeroInt ?? '';
        _colonia.text = d.colonia;
        _ciudad.text = d.ciudad;
        _estado.text = d.estado;
        _cp.text = d.codigoPostal;
      });
    } catch (_) {
      // Sin dirección guardada o sin red: el formulario queda vacío.
    }
  }

  void _avisar(String msg, {bool error = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), backgroundColor: error ? ChaacColors.redDark : null));
  }

  Future<void> _guardarDatos() async {
    if (!_formDatos.currentState!.validate()) return;
    setState(() => _guardandoDatos = true);
    try {
      await _auth.actualizarPerfil(nombre: _nombre.text.trim(), email: _correo.text.trim().toLowerCase());
      if (mounted) _avisar('Perfil actualizado.');
    } on ApiException catch (e) {
      if (mounted) _avisar(e.mensaje, error: true);
    } finally {
      if (mounted) setState(() => _guardandoDatos = false);
    }
  }

  Future<void> _guardarDireccion() async {
    if (!_formDir.currentState!.validate()) return;
    setState(() => _guardandoDir = true);
    try {
      await _tienda.guardarDireccion(Direccion(
        calle: _calle.text.trim(),
        numeroExt: _numExt.text.trim(),
        numeroInt: _numInt.text.trim().isEmpty ? null : _numInt.text.trim(),
        colonia: _colonia.text.trim(),
        ciudad: _ciudad.text.trim(),
        estado: _estado.text.trim(),
        codigoPostal: _cp.text.trim(),
      ));
      if (mounted) _avisar('Dirección guardada. Se usará al pagar.');
    } on ApiException catch (e) {
      if (mounted) _avisar(e.mensaje, error: true);
    } finally {
      if (mounted) setState(() => _guardandoDir = false);
    }
  }

  Future<void> _guardarPassword() async {
    if (!_formPass.currentState!.validate()) return;
    setState(() => _guardandoPass = true);
    try {
      await _auth.cambiarPassword(actual: _actual.text, nueva: _nueva.text);
      _actual.clear();
      _nueva.clear();
      _confirmar.clear();
      if (mounted) _avisar('Contraseña actualizada.');
    } on ApiException catch (e) {
      if (mounted) _avisar(e.mensaje, error: true);
    } finally {
      if (mounted) setState(() => _guardandoPass = false);
    }
  }

  Future<void> _cambiarHuella(bool activar) async {
    if (!activar) {
      await _auth.desactivarHuella();
      if (mounted) _avisar('Huella desactivada. Entrarás con tu contraseña.');
      return;
    }
    // 1) Contraseña (se comprueba con el servidor y se guarda cifrada en el teléfono).
    final password = await _pedirContrasena();
    if (password == null || !mounted) return;
    try {
      // 2) Huella: confirma que el dueño del teléfono es quien la activa.
      final ok = await BiometriaService.instancia.autenticar('Confirma tu huella para activarla en Chaac Xanab');
      if (!ok) return;
      await _auth.activarHuella(password);
      if (mounted) _avisar('Huella activada. Podrás entrar con tu huella desde el inicio de sesión.');
    } on ErrorBiometria catch (e) {
      if (mounted) _avisar(e.mensaje, error: true);
    } on ApiException catch (e) {
      if (mounted) _avisar(e.status == 401 ? 'La contraseña no es correcta.' : e.mensaje, error: true);
    }
  }

  Future<String?> _pedirContrasena() {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Activar huella'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Escribe tu contraseña una vez. Se guarda cifrada en este teléfono y la huella la usa para iniciar sesión.'),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            obscureText: true,
            autofocus: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'Contraseña'),
            onSubmitted: (v) => Navigator.pop(ctx, v.isEmpty ? null : v),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.isEmpty ? null : ctrl.text),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            child: const Text('CONTINUAR'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Editar perfil', style: TextStyle(fontWeight: FontWeight.w800))),
      body: ListenableBuilder(
        listenable: _auth,
        builder: (context, _) => ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
          _Seccion(
            titulo: 'Tus datos',
            child: Form(
              key: _formDatos,
              child: Column(children: [
                TextFormField(
                  controller: _nombre,
                  decoration: const InputDecoration(labelText: 'Nombre'),
                  validator: (v) => Validaciones.requerido(v, mensaje: 'Escribe tu nombre'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _correo,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Correo'),
                  validator: Validaciones.correoLogin,
                ),
                const SizedBox(height: 14),
                _Boton(texto: 'GUARDAR DATOS', cargando: _guardandoDatos, onPressed: _guardarDatos),
              ]),
            ),
          ),
          _Seccion(
            titulo: 'Dirección de envío',
            child: Form(
              key: _formDir,
              child: Column(children: [
                _Campo(_calle, 'Calle'),
                Row(children: [
                  Expanded(child: _Campo(_numExt, 'Núm. exterior')),
                  const SizedBox(width: 10),
                  Expanded(child: _Campo(_numInt, 'Núm. interior (opcional)', obligatorio: false)),
                ]),
                _Campo(_colonia, 'Colonia'),
                Row(children: [
                  Expanded(child: _Campo(_ciudad, 'Ciudad')),
                  const SizedBox(width: 10),
                  Expanded(child: _Campo(_estado, 'Estado')),
                ]),
                TextFormField(
                  controller: _cp,
                  keyboardType: TextInputType.number,
                  maxLength: 5,
                  decoration: const InputDecoration(labelText: 'Código postal', counterText: ''),
                  validator: Validaciones.codigoPostal,
                ),
                const SizedBox(height: 14),
                _Boton(texto: 'GUARDAR DIRECCIÓN', cargando: _guardandoDir, onPressed: _guardarDireccion),
              ]),
            ),
          ),
          _Seccion(
            titulo: 'Cambiar contraseña',
            child: Form(
              key: _formPass,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                TextFormField(
                  controller: _actual,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Contraseña actual'),
                  validator: (v) => (v == null || v.isEmpty) ? 'Escribe tu contraseña actual' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _nueva,
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: const InputDecoration(labelText: 'Nueva contraseña'),
                  validator: (v) => Validaciones.password(v ?? ''),
                ),
                const SizedBox(height: 8),
                ...Validaciones.reglasPassword(_nueva.text).entries.map((r) => Row(children: [
                      Icon(r.value ? Icons.check_circle : Icons.radio_button_unchecked,
                          size: 16, color: r.value ? ChaacColors.teal : ChaacColors.gray400),
                      const SizedBox(width: 6),
                      Text(r.key, style: const TextStyle(fontSize: 13)),
                    ])),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _confirmar,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Confirmar nueva contraseña'),
                  validator: (v) => v != _nueva.text ? 'Las contraseñas no coinciden' : null,
                ),
                const SizedBox(height: 14),
                _Boton(texto: 'CAMBIAR CONTRASEÑA', cargando: _guardandoPass, onPressed: _guardarPassword),
              ]),
            ),
          ),
          _Seccion(
            titulo: 'Huella digital',
            child: _huellaDisponible
                ? SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _auth.huellaActiva,
                    onChanged: _cambiarHuella,
                    activeThumbColor: ChaacColors.teal,
                    title: Text(_auth.huellaActiva ? '✓ Huella activa' : 'Entrar con huella',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('Entra con tu huella desde el inicio de sesión y al abrir la app. '
                        'Tu huella nunca sale del teléfono y tu contraseña se guarda cifrada en él.'),
                  )
                : const Text('Este teléfono no tiene huella configurada. Agrégala en los ajustes del teléfono para usarla aquí.',
                    style: TextStyle(color: ChaacColors.gray400)),
          ),
        ]),
      ),
    );
  }
}

class _Seccion extends StatelessWidget {
  final String titulo;
  final Widget child;
  const _Seccion({required this.titulo, required this.child});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titulo.toUpperCase(),
              style: const TextStyle(color: ChaacColors.gray400, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1)),
          const SizedBox(height: 10),
          child,
        ]),
      );
}

class _Campo extends StatelessWidget {
  final TextEditingController controller;
  final String etiqueta;
  final bool obligatorio;
  const _Campo(this.controller, this.etiqueta, {this.obligatorio = true});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          controller: controller,
          decoration: InputDecoration(labelText: etiqueta),
          validator: obligatorio ? (v) => Validaciones.requerido(v) : null,
        ),
      );
}

class _Boton extends StatelessWidget {
  final String texto;
  final bool cargando;
  final VoidCallback onPressed;
  const _Boton({required this.texto, required this.cargando, required this.onPressed});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: cargando ? null : onPressed,
          child: cargando
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
              : Text(texto),
        ),
      );
}

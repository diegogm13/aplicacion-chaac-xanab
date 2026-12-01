import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/biometria_service.dart';
import '../theme.dart';
import 'home_shell.dart';
import 'login_screen.dart';

/// Al abrir la app con "entrar con huella" activo: pide la huella antes de mostrar la tienda.
class BloqueoHuellaScreen extends StatefulWidget {
  const BloqueoHuellaScreen({super.key});

  @override
  State<BloqueoHuellaScreen> createState() => _BloqueoHuellaScreenState();
}

class _BloqueoHuellaScreenState extends State<BloqueoHuellaScreen> {
  bool _pidiendo = false;
  String? _mensaje;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _pedirHuella());
  }

  Future<void> _pedirHuella() async {
    if (_pidiendo) return;
    setState(() {
      _pidiendo = true;
      _mensaje = null;
    });
    try {
      final ok = await BiometriaService.instancia.autenticar('Usa tu huella para entrar a Chaac Xanab');
      if (!mounted) return;
      if (ok) {
        AuthService.instancia.desbloquearConHuella();
        Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const HomeShell()));
        return;
      }
      setState(() => _mensaje = 'No se reconoció la huella. Intenta de nuevo.');
    } on ErrorBiometria catch (e) {
      if (mounted) setState(() => _mensaje = e.mensaje);
    } finally {
      if (mounted) setState(() => _pidiendo = false);
    }
  }

  Future<void> _usarContrasena() async {
    await AuthService.instancia.logout();
    if (!mounted) return;
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const LoginScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final nombre = AuthService.instancia.usuario?.primerNombre ?? '';
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Icon(Icons.fingerprint, size: 96, color: ChaacColors.teal),
            const SizedBox(height: 18),
            Text(nombre.isEmpty ? 'Hola' : 'Hola, $nombre',
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            const Text('Usa tu huella para entrar a tu cuenta.',
                textAlign: TextAlign.center, style: TextStyle(color: ChaacColors.gray400, fontSize: 15)),
            if (_mensaje != null) ...[
              const SizedBox(height: 16),
              Text(_mensaje!, textAlign: TextAlign.center, style: const TextStyle(color: ChaacColors.redDark)),
            ],
            const SizedBox(height: 28),
            FilledButton.icon(
              onPressed: _pidiendo ? null : _pedirHuella,
              icon: const Icon(Icons.fingerprint),
              label: Text(_pidiendo ? 'ESPERANDO HUELLA…' : 'USAR HUELLA'),
            ),
            const SizedBox(height: 12),
            TextButton(onPressed: _usarContrasena, child: const Text('Entrar con contraseña')),
          ]),
        ),
      ),
    );
  }
}

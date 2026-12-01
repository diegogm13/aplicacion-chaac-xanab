import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

/// Huella / desbloqueo biométrico del teléfono (local_auth).
///
/// La huella nunca sale del teléfono: el sistema operativo solo responde "es el dueño" o "no".
/// La app la usa para desbloquear la sesión guardada en lugar de pedir la contraseña cada vez.
class BiometriaService {
  BiometriaService._(this._auth);

  /// Instancia que usa la app. En las pruebas se reemplaza con [BiometriaService.simulada].
  static BiometriaService instancia = BiometriaService._(LocalAuthentication());

  final LocalAuthentication? _auth;
  bool Function()? _disponibleSimulado;
  bool Function()? _resultadoSimulado;

  /// Para pruebas: sin sensor real.
  factory BiometriaService.simulada({required bool disponible, required bool reconoce}) {
    final s = BiometriaService._(null);
    s._disponibleSimulado = () => disponible;
    s._resultadoSimulado = () => reconoce;
    return s;
  }

  /// ¿El teléfono tiene huella (u otra biometría) configurada?
  Future<bool> disponible() async {
    if (_disponibleSimulado != null) return _disponibleSimulado!();
    try {
      final auth = _auth!;
      if (!await auth.isDeviceSupported()) return false;
      return (await auth.getAvailableBiometrics()).isNotEmpty;
    } on PlatformException {
      return false;
    } on LocalAuthException {
      return false;
    } on MissingPluginException {
      return false; // escritorio o pruebas sin el plugin
    }
  }

  /// Pide la huella. Devuelve true si el sistema reconoce al dueño; lanza [ErrorBiometria]
  /// con un mensaje para la pantalla si no se puede usar (bloqueo por intentos, sin huellas…).
  Future<bool> autenticar(String motivo) async {
    if (_resultadoSimulado != null) return _resultadoSimulado!();
    try {
      return await _auth!.authenticate(localizedReason: motivo, biometricOnly: true, persistAcrossBackgrounding: true);
    } on LocalAuthException catch (e) {
      throw ErrorBiometria(switch (e.code) {
        LocalAuthExceptionCode.temporaryLockout || LocalAuthExceptionCode.biometricLockout =>
          'Demasiados intentos. Espera un momento o entra con tu contraseña.',
        LocalAuthExceptionCode.noBiometricsEnrolled => 'No tienes huellas registradas en el teléfono.',
        LocalAuthExceptionCode.noBiometricHardware => 'Este teléfono no tiene lector de huella.',
        _ => 'No se pudo usar la huella. Intenta de nuevo.',
      });
    } on PlatformException {
      throw ErrorBiometria('No se pudo usar la huella. Intenta de nuevo.');
    }
  }
}

class ErrorBiometria implements Exception {
  final String mensaje;
  ErrorBiometria(this.mensaje);
  @override
  String toString() => mensaje;
}

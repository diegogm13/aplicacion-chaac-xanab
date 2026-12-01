import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/tienda.dart';
import 'api_client.dart';

/// Sesión del usuario: login contra /api/auth, token y huella en el almacén seguro del teléfono.
///
/// El almacén seguro (flutter_secure_storage) cifra con el Android Keystore; nada sensible se
/// guarda en texto plano. Antes el token vivía en shared_preferences (pendiente de la sección 9.1).
class AuthService extends ChangeNotifier {
  AuthService._();
  static final instancia = AuthService._();

  static const _claveToken = 'jwt';
  static const _claveHuellaCorreo = 'huella_correo';
  static const _claveHuellaPass = 'huella_pass';
  final _api = ApiClient.instancia;
  final _seguro = const FlutterSecureStorage();

  UsuarioSesion? usuario;
  bool get conSesion => usuario != null;

  /// "Entrar con huella" activo: hay credenciales cifradas para este correo.
  String? correoHuella;
  bool get huellaActiva => correoHuella != null;

  /// La sesión está guardada pero falta desbloquearla con la huella (al abrir la app).
  bool get requiereHuella => conSesion && huellaActiva && !_desbloqueada;
  bool _desbloqueada = false;

  /// Recupera la sesión guardada al abrir la app.
  Future<void> restaurar() async {
    _desbloqueada = false;
    correoHuella = await _seguro.read(key: _claveHuellaCorreo);
    var token = await _seguro.read(key: _claveToken);
    if (token == null) {
      // Migración: versiones anteriores guardaban el token en shared_preferences.
      final prefs = await SharedPreferences.getInstance();
      token = prefs.getString(_claveToken);
      if (token != null) {
        await _seguro.write(key: _claveToken, value: token);
        await prefs.remove(_claveToken);
      }
    }
    if (token == null) {
      notifyListeners();
      return;
    }
    _api.token = token;
    try {
      usuario = UsuarioSesion.fromJson(await _api.get('/auth/me') as Map<String, dynamic>);
    } on ApiException catch (e) {
      // Token vencido: se borra. Sin red: se conserva para reintentar luego.
      if (e.noAutorizado) await _limpiar();
    }
    notifyListeners();
  }

  Future<void> login(String email, String password) async {
    try {
      final r = await _api.post('/auth/login', {'email': email, 'password': password}) as Map<String, dynamic>;
      _api.token = r['token'] as String;
    } on ApiException catch (e) {
      // Se conserva el cuerpo para que la pantalla sepa, por ejemplo, que el correo no está verificado.
      throw ApiException(_traducir(e), status: e.status, cuerpo: e.cuerpo);
    }
    usuario = UsuarioSesion.fromJson(await _api.get('/auth/me') as Map<String, dynamic>);
    _desbloqueada = true; // entró con contraseña
    await _seguro.write(key: _claveToken, value: _api.token!);
    notifyListeners();
  }

  /// La huella del teléfono reconoció al dueño: se entra con la sesión guardada.
  void desbloquearConHuella() {
    _desbloqueada = true;
    notifyListeners();
  }

  /// Activa "entrar con huella". Comprueba la contraseña con el servidor y la guarda cifrada
  /// en el almacén seguro; la huella la confirma antes la pantalla.
  Future<void> activarHuella(String password) async {
    final email = usuario?.email;
    if (email == null) throw ApiException('Inicia sesión para activar la huella.');
    await login(email, password); // lanza ApiException si la contraseña no es correcta
    await _seguro.write(key: _claveHuellaCorreo, value: email);
    await _seguro.write(key: _claveHuellaPass, value: password);
    correoHuella = email;
    notifyListeners();
  }

  Future<void> desactivarHuella() async {
    await _seguro.delete(key: _claveHuellaCorreo);
    await _seguro.delete(key: _claveHuellaPass);
    correoHuella = null;
    notifyListeners();
  }

  /// Inicia sesión con las credenciales guardadas (después de que la huella reconoció al dueño).
  Future<void> entrarConHuella() async {
    final email = await _seguro.read(key: _claveHuellaCorreo);
    final pass = await _seguro.read(key: _claveHuellaPass);
    if (email == null || pass == null) {
      await desactivarHuella();
      throw ApiException('La huella ya no está activa. Entra con tu contraseña.');
    }
    try {
      await login(email, pass);
    } on ApiException catch (e) {
      if (e.status == 401 && !esCorreoSinVerificar(e) && e.cuerpo?['message'] != 'ACCOUNT_LOCKED') {
        // La contraseña cambió en otro lado: la huella deja de servir hasta volver a activarla.
        await desactivarHuella();
        throw ApiException('Tu contraseña cambió. Entra con tu contraseña y vuelve a activar la huella.', status: 401);
      }
      rethrow;
    }
  }

  /// PUT /auth/me — nombre y correo.
  Future<void> actualizarPerfil({required String nombre, required String email}) async {
    await _api.put('/auth/me', {'name': nombre, 'email': email});
    usuario = UsuarioSesion.fromJson(await _api.get('/auth/me') as Map<String, dynamic>);
    if (huellaActiva && correoHuella != usuario!.email) {
      await _seguro.write(key: _claveHuellaCorreo, value: usuario!.email);
      correoHuella = usuario!.email;
    }
    notifyListeners();
  }

  /// PUT /auth/me/password — el backend comprueba la contraseña actual.
  Future<void> cambiarPassword({required String actual, required String nueva}) async {
    await _api.put('/auth/me/password', {'currentPassword': actual, 'newPassword': nueva});
    if (huellaActiva) await _seguro.write(key: _claveHuellaPass, value: nueva);
  }

  /// POST /auth/resend-verification — vuelve a mandar el correo de verificación.
  Future<String> reenviarVerificacion(String email) async {
    final r = await _api.post('/auth/resend-verification', {'email': email.trim().toLowerCase()});
    return (r is Map<String, dynamic> ? r['message'] as String? : null) ??
        'Si el correo existe y no está verificado, recibirás un nuevo enlace.';
  }

  static bool esCorreoSinVerificar(ApiException e) => e.cuerpo?['message'] == 'EMAIL_NOT_VERIFIED';

  Future<String> registrar(String nombre, String email, String password) async {
    final r = await _api.post('/auth/register', {'name': nombre, 'email': email, 'password': password});
    return (r as Map<String, dynamic>)['message'] as String? ?? 'Cuenta creada. Revisa tu correo.';
  }

  /// Cierra la sesión. La huella sigue activa para poder volver a entrar con ella desde el login.
  Future<void> logout() async {
    try {
      await _api.post('/auth/logout', {});
    } catch (_) {
      // Aunque falle la red, la sesión local se cierra.
    }
    await _limpiar();
    notifyListeners();
  }

  /// Llamar cuando una petición autenticada responde 401.
  Future<void> sesionExpirada() async {
    await _limpiar();
    notifyListeners();
  }

  Future<void> _limpiar() async {
    usuario = null;
    _api.token = null;
    _desbloqueada = false;
    await _seguro.delete(key: _claveToken);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_claveToken);
  }

  String _traducir(ApiException e) {
    switch (e.mensaje) {
      case 'EMAIL_NOT_VERIFIED':
        return 'Tu correo aún no está verificado. Revisa tu bandeja de entrada.';
      case 'ACCOUNT_LOCKED':
        final min = e.cuerpo?['retryAfterMinutes'];
        return 'Cuenta bloqueada por intentos fallidos. Intenta en ${min ?? 'unos'} minutos.';
      default:
        return e.mensaje;
    }
  }
}

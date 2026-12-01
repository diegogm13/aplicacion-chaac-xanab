import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/tienda.dart';
import 'api_client.dart';

/// Sesión del usuario: login contra /api/auth y token guardado en el teléfono.
class AuthService extends ChangeNotifier {
  AuthService._();
  static final instancia = AuthService._();

  static const _claveToken = 'jwt';
  static const _claveHuella = 'huella_activa';
  final _api = ApiClient.instancia;

  UsuarioSesion? usuario;
  bool get conSesion => usuario != null;

  /// El usuario activó "entrar con huella": al abrir la app se pide la huella antes de entrar.
  bool huellaActiva = false;

  /// La sesión está guardada pero falta desbloquearla con la huella.
  bool get requiereHuella => conSesion && huellaActiva && !_desbloqueada;
  bool _desbloqueada = false;

  /// Recupera la sesión guardada al abrir la app.
  Future<void> restaurar() async {
    final prefs = await SharedPreferences.getInstance();
    huellaActiva = prefs.getBool(_claveHuella) ?? false;
    _desbloqueada = false;
    final token = prefs.getString(_claveToken);
    if (token == null) return;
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
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_claveToken, _api.token!);
    notifyListeners();
  }

  /// La huella del teléfono reconoció al dueño: se entra con la sesión guardada.
  void desbloquearConHuella() {
    _desbloqueada = true;
    notifyListeners();
  }

  Future<void> cambiarHuella(bool activa) async {
    huellaActiva = activa;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_claveHuella, activa);
    notifyListeners();
  }

  /// PUT /auth/me — nombre y correo.
  Future<void> actualizarPerfil({required String nombre, required String email}) async {
    await _api.put('/auth/me', {'name': nombre, 'email': email});
    usuario = UsuarioSesion.fromJson(await _api.get('/auth/me') as Map<String, dynamic>);
    notifyListeners();
  }

  /// PUT /auth/me/password — el backend comprueba la contraseña actual.
  Future<void> cambiarPassword({required String actual, required String nueva}) async {
    await _api.put('/auth/me/password', {'currentPassword': actual, 'newPassword': nueva});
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
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_claveToken);
    // La huella desbloquea una sesión guardada; sin sesión no tiene sentido mantenerla activa.
    huellaActiva = false;
    await prefs.remove(_claveHuella);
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

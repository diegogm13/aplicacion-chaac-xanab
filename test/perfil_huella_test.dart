// Perfil editable, reenvío de verificación y entrar con huella (igual que en la web).
import 'dart:convert';

import 'package:chaac_xanab_app/screens/bloqueo_huella_screen.dart';
import 'package:chaac_xanab_app/screens/editar_perfil_screen.dart';
import 'package:chaac_xanab_app/screens/home_shell.dart';
import 'package:chaac_xanab_app/screens/login_screen.dart';
import 'package:chaac_xanab_app/services/api_client.dart';
import 'package:chaac_xanab_app/services/auth_service.dart';
import 'package:chaac_xanab_app/services/biometria_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

http.Response json(Object cuerpo, [int status = 200]) =>
    http.Response(jsonEncode(cuerpo), status, headers: {'content-type': 'application/json; charset=utf-8'});

const yo = {'id': 'u1', 'name': 'Ana López', 'email': 'ana@chaac.mx', 'role': 'customer'};

/// API simulada que registra las peticiones.
final peticiones = <http.Request>[];
MockClient api({bool sinVerificar = false}) => MockClient((req) async {
      peticiones.add(req);
      final r = req.url.path;
      if (r.endsWith('/auth/login')) {
        return sinVerificar
            ? json({'message': 'EMAIL_NOT_VERIFIED', 'statusCode': 401}, 401)
            : json({'token': 'jwt-nuevo'}, 201);
      }
      if (r.endsWith('/auth/me') && req.method == 'GET') return json(yo);
      if (r.endsWith('/auth/me/direccion') && req.method == 'GET') {
        return json({'id': 'd1', 'user_id': 'u1', 'calle': 'Calle 60', 'numero_ext': '9', 'colonia': 'Centro',
          'ciudad': 'Mérida', 'estado': 'Yucatán', 'codigo_postal': '97000', 'created_at': '2026-01-01'});
      }
      if (req.method == 'PUT' || r.endsWith('/resend-verification')) {
        return json({'message': 'Si el correo existe y no está verificado, recibirás un nuevo enlace.'}, req.method == 'PUT' ? 200 : 201);
      }
      if (r.endsWith('/productos') || r.endsWith('/categorias')) return json([]);
      return json({}, 404);
    });

void usar(MockClient c) => ApiClient.instancia
  ..cliente = c
  ..esperaBase = Duration.zero;

void main() {
  setUp(() {
    peticiones.clear();
    SharedPreferences.setMockInitialValues({});
  });

  group('Sesión y huella', () {
    test('con sesión guardada y huella activa, hay que desbloquear con la huella', () async {
      SharedPreferences.setMockInitialValues({'jwt': 'jwt-guardado', 'huella_activa': true});
      usar(api());
      final auth = AuthService.instancia;
      await auth.restaurar();
      expect(auth.conSesion, isTrue);
      expect(auth.requiereHuella, isTrue);
      auth.desbloquearConHuella();
      expect(auth.requiereHuella, isFalse);
    });

    test('sin huella activa entra directo; cerrar sesión desactiva la huella', () async {
      SharedPreferences.setMockInitialValues({'jwt': 'jwt-guardado'});
      usar(api());
      final auth = AuthService.instancia;
      await auth.restaurar();
      expect(auth.requiereHuella, isFalse);
      await auth.cambiarHuella(true);
      await auth.logout();
      expect(auth.huellaActiva, isFalse);
      expect((await SharedPreferences.getInstance()).getBool('huella_activa'), isNull);
    });
  });

  group('Pantalla de bloqueo con huella', () {
    testWidgets('huella no reconocida: avisa y permite reintentar o usar contraseña', (t) async {
      SharedPreferences.setMockInitialValues({'jwt': 'jwt-guardado', 'huella_activa': true});
      usar(api());
      await AuthService.instancia.restaurar();
      BiometriaService.instancia = BiometriaService.simulada(disponible: true, reconoce: false);
      await t.pumpWidget(const MaterialApp(home: BloqueoHuellaScreen()));
      await t.pumpAndSettle();
      expect(find.text('No se reconoció la huella. Intenta de nuevo.'), findsOneWidget);
      expect(find.text('USAR HUELLA'), findsOneWidget);
      expect(find.text('Entrar con contraseña'), findsOneWidget);
    });

    testWidgets('huella reconocida: entra a la tienda', (t) async {
      SharedPreferences.setMockInitialValues({'jwt': 'jwt-guardado', 'huella_activa': true});
      usar(api());
      await AuthService.instancia.restaurar();
      BiometriaService.instancia = BiometriaService.simulada(disponible: true, reconoce: true);
      await t.pumpWidget(const MaterialApp(home: BloqueoHuellaScreen()));
      await t.pumpAndSettle();
      expect(find.byType(HomeShell), findsOneWidget);
      expect(AuthService.instancia.requiereHuella, isFalse);
    });
  });

  group('Reenviar verificación', () {
    testWidgets('correo sin verificar: aparece el botón y reenvía el correo', (t) async {
      usar(api(sinVerificar: true));
      await t.pumpWidget(const MaterialApp(home: LoginScreen()));
      await t.enterText(find.byType(TextField).at(0), 'nuevo@chaac.mx');
      await t.enterText(find.byType(TextField).at(1), 'Segura#2026');
      await t.tap(find.text('INICIAR SESIÓN'));
      await t.pumpAndSettle();
      expect(find.textContaining('no está verificado'), findsOneWidget);
      await t.tap(find.text('Reenviar correo de verificación'));
      await t.pumpAndSettle();
      final reenvio = peticiones.where((r) => r.url.path.endsWith('/resend-verification')).single;
      expect(jsonDecode(reenvio.body), {'email': 'nuevo@chaac.mx'});
      expect(find.textContaining('recibirás un nuevo enlace'), findsOneWidget);
    });
  });

  group('Editar perfil', () {
    Future<void> abrir(WidgetTester t) async {
      SharedPreferences.setMockInitialValues({'jwt': 'jwt-guardado'});
      usar(api());
      await AuthService.instancia.restaurar();
      BiometriaService.instancia = BiometriaService.simulada(disponible: true, reconoce: true);
      await t.binding.setSurfaceSize(const Size(500, 2600));
      await t.pumpWidget(const MaterialApp(home: EditarPerfilScreen()));
      await t.pumpAndSettle();
    }

    testWidgets('precarga la dirección y al guardar envía solo los campos permitidos', (t) async {
      await abrir(t);
      expect(find.text('Calle 60'), findsOneWidget);
      await t.tap(find.text('GUARDAR DIRECCIÓN'));
      await t.pumpAndSettle();
      final put = peticiones.where((r) => r.method == 'PUT' && r.url.path.endsWith('/auth/me/direccion')).single;
      final cuerpo = jsonDecode(put.body) as Map<String, dynamic>;
      expect(cuerpo.keys, unorderedEquals(['calle', 'numero_ext', 'colonia', 'ciudad', 'estado', 'codigo_postal']));
      expect(find.text('Dirección guardada. Se usará al pagar.'), findsOneWidget);
    });

    testWidgets('contraseña: valida reglas y que coincidan antes de enviarla', (t) async {
      await abrir(t);
      await t.enterText(find.widgetWithText(TextFormField, 'Contraseña actual'), 'Actual#2026');
      await t.enterText(find.widgetWithText(TextFormField, 'Nueva contraseña'), 'Nueva#2026x');
      await t.enterText(find.widgetWithText(TextFormField, 'Confirmar nueva contraseña'), 'Otra#2026x');
      await t.tap(find.widgetWithText(FilledButton, 'CAMBIAR CONTRASEÑA'));
      await t.pumpAndSettle();
      expect(find.text('Las contraseñas no coinciden'), findsOneWidget);
      expect(peticiones.where((r) => r.url.path.endsWith('/auth/me/password')), isEmpty);

      await t.enterText(find.widgetWithText(TextFormField, 'Confirmar nueva contraseña'), 'Nueva#2026x');
      await t.tap(find.widgetWithText(FilledButton, 'CAMBIAR CONTRASEÑA'));
      await t.pumpAndSettle();
      final put = peticiones.where((r) => r.url.path.endsWith('/auth/me/password')).single;
      expect(jsonDecode(put.body), {'currentPassword': 'Actual#2026', 'newPassword': 'Nueva#2026x'});
    });

    testWidgets('activar la huella pide confirmarla y queda activa', (t) async {
      await abrir(t);
      await t.tap(find.byType(Switch));
      await t.pumpAndSettle();
      expect(AuthService.instancia.huellaActiva, isTrue);
      expect(find.text('✓ Huella activa'), findsOneWidget);
    });
  });
}

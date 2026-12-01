// Buscador real: resultados de la API (Elasticsearch) y respaldo en Nike.
import 'dart:convert';

import 'package:chaac_xanab_app/models/busqueda.dart';
import 'package:chaac_xanab_app/screens/tienda_screen.dart';
import 'package:chaac_xanab_app/services/api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, dynamic> producto(String id, String nombre, {int stock = 5}) => {
      'id': id, 'name': nombre, 'price': 2000, 'stock': stock, 'image_url': '', 'sizes': ['26'],
      'categorias': {'name': 'Running', 'slug': 'running'},
    };

http.Response json(Object cuerpo) =>
    http.Response(jsonEncode(cuerpo), 200, headers: {'content-type': 'application/json; charset=utf-8'});

/// API simulada: catálogo, categorías y búsqueda.
MockClient api({required Map<String, dynamic> Function(String q) busqueda}) => MockClient((req) async {
      final ruta = req.url.path;
      if (ruta.endsWith('/categorias')) return json([{'id': 'c1', 'name': 'Running', 'slug': 'running'}]);
      if (ruta.endsWith('/productos')) return json([producto('p1', 'Nike Pegasus 40', stock: 21), producto('p2', 'Adidas Boston 12')]);
      if (ruta.endsWith('/busqueda')) return json(busqueda(req.url.queryParameters['q'] ?? ''));
      return http.Response('{}', 404);
    });

void usar(MockClient cliente) {
  ApiClient.instancia
    ..cliente = cliente
    ..esperaBase = Duration.zero;
}

Future<void> abrirTienda(WidgetTester t, MockClient cliente) async {
  usar(cliente);
  await t.pumpWidget(const MaterialApp(home: Scaffold(body: TiendaScreen())));
  await t.pumpAndSettle();
}

Future<void> escribir(WidgetTester t, String texto) async {
  await t.enterText(find.byType(TextField).first, texto);
  await t.pump(const Duration(milliseconds: 450)); // espera de 400 ms antes de consultar
  await t.pumpAndSettle();
}

void main() {
  test('ResultadoBusqueda interpreta propios, externos y el enlace oficial', () {
    final r = ResultadoBusqueda.fromJson('pegasus 41', {
      'ownProducts': [],
      'externalProducts': [
        {'name': 'Nike Pegasus 41', 'brand': 'Nike', 'price': 140, 'currency': 'USD', 'retailer': 'nike.com', 'productUrl': 'https://www.nike.com/p/1'},
        {'name': 'Sin enlace', 'productUrl': ''},
      ],
      'officialSearchUrl': 'https://www.nike.com/mx/w?q=pegasus%2041',
    });
    expect(r.externos, hasLength(1)); // sin URL no hay a dónde mandar al usuario
    expect(r.externos.first.esTiendaOficial, isTrue);
    expect(r.urlOficial, contains('nike.com/mx/w'));
  });

  testWidgets('con resultados propios muestra los de la API con el stock real del catálogo', (t) async {
    await abrirTienda(t, api(busqueda: (_) => {
          'ownProducts': [producto('p1', 'Nike Pegasus 40', stock: 1)], // Elasticsearch solo sabe "disponible"
          'externalProducts': [],
          'motor': 'elasticsearch',
        }));
    await escribir(t, 'pegsus'); // con error de escritura: lo resuelve Elasticsearch en el backend
    expect(find.text('1 modelo para «pegsus»'), findsOneWidget);
    expect(find.text('Nike Pegasus 40'), findsOneWidget);
    expect(find.text('Adidas Boston 12'), findsNothing);
  });

  testWidgets('sin resultados propios muestra los de Nike y el botón al buscador oficial', (t) async {
    await abrirTienda(t, api(busqueda: (q) => {
          'ownProducts': [],
          'externalProducts': [
            {'name': 'Nike Vomero 18', 'brand': 'Nike', 'price': 160, 'currency': 'USD', 'retailer': 'nike.com', 'productUrl': 'https://www.nike.com/p/2'},
          ],
          'officialSearchUrl': 'https://www.nike.com/mx/w?q=$q',
        }));
    await escribir(t, 'vomero');
    expect(find.text('No tenemos «vomero» en Chaac Xanab'), findsOneWidget);
    expect(find.text('Buscar «vomero» en Nike.com'), findsOneWidget);
    expect(find.text('Nike Vomero 18'), findsOneWidget);
    expect(find.text('NIKE.COM'), findsOneWidget);
    expect(find.text('Encontramos estas opciones en Nike.com.'), findsOneWidget);
    expect(find.text('160 USD'), findsOneWidget); // sin signo de pesos en otra moneda
  });

  testWidgets('si la búsqueda falla, filtra el catálogo descargado', (t) async {
    final cliente = MockClient((req) async {
      if (req.url.path.endsWith('/busqueda')) throw http.ClientException('sin red');
      if (req.url.path.endsWith('/categorias')) return json([]);
      return json([producto('p1', 'Nike Pegasus 40'), producto('p2', 'Adidas Boston 12')]);
    });
    usar(cliente);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: TiendaScreen())));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'adidas');
    await t.pump(const Duration(milliseconds: 450));
    await t.pumpAndSettle(const Duration(seconds: 3)); // el ApiClient reintenta antes de rendirse
    expect(find.text('Adidas Boston 12'), findsOneWidget);
    expect(find.text('1 modelo · búsqueda sin conexión'), findsOneWidget);
  });
}

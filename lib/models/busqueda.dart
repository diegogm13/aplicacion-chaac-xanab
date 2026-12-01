import 'producto.dart';

/// Producto de una tienda externa (Nike) que la API devuelve cuando Chaac Xanab no tiene lo buscado.
class ProductoExterno {
  final String nombre;
  final String? marca;
  final String? imagenUrl;
  final double? precio;
  final String? moneda;
  final String? tienda;
  final String url;

  const ProductoExterno({
    required this.nombre,
    this.marca,
    this.imagenUrl,
    this.precio,
    this.moneda,
    this.tienda,
    required this.url,
  });

  factory ProductoExterno.fromJson(Map<String, dynamic> j) => ProductoExterno(
        nombre: j['name'] as String? ?? '',
        marca: j['brand'] as String?,
        imagenUrl: j['imageUrl'] as String?,
        precio: (j['price'] as num?)?.toDouble(),
        moneda: j['currency'] as String?,
        tienda: j['retailer'] as String?,
        url: j['productUrl'] as String? ?? '',
      );

  bool get esTiendaOficial => tienda?.endsWith('nike.com') ?? false;
}

/// Respuesta de GET /api/busqueda: primero el catálogo propio (Elasticsearch); si no hay nada,
/// productos de Nike y el enlace al buscador oficial de nike.com.
class ResultadoBusqueda {
  final String consulta;
  final List<Producto> propios;
  final List<ProductoExterno> externos;
  final String? urlOficial;
  final String? motor;

  const ResultadoBusqueda({
    required this.consulta,
    required this.propios,
    required this.externos,
    this.urlOficial,
    this.motor,
  });

  factory ResultadoBusqueda.fromJson(String consulta, Map<String, dynamic> j) => ResultadoBusqueda(
        consulta: consulta,
        propios: ((j['ownProducts'] as List<dynamic>?) ?? const [])
            .map((e) => Producto.fromJson(e as Map<String, dynamic>))
            .toList(),
        externos: ((j['externalProducts'] as List<dynamic>?) ?? const [])
            .map((e) => ProductoExterno.fromJson(e as Map<String, dynamic>))
            .where((p) => p.url.isNotEmpty)
            .toList(),
        urlOficial: j['officialSearchUrl'] as String?,
        motor: j['motor'] as String?,
      );
}

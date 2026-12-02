/// Dueños de locales ("Recomanat per Terrazeo"). El cobro (5 €/mes con
/// Stripe) se hace fuera de la app: la app solo abre un correo con el local
/// ya indicado y nosotros respondemos con el enlace de pago. Así la app no
/// lleva a ningún medio de pago, ni en Android ni en iPhone (normas de pago
/// de Google Play y App Store). Ver MONETIZACION.md.
class LocalesConfig {
  /// Interruptor de "Recomanat per Terrazeo" (locales destacados de pago).
  ///
  /// Con `false` la app no descarga `recomanats.json`, no enseña ningún
  /// local destacado (ni etiqueta, ni estrella, ni orden preferente, ni el
  /// filtro "Solo destacados") y no ofrece a los locales aparecer como
  /// destacados ("Aparece como Destacado" y "¿Tienes un local?"). El correo
  /// gratuito "Reclámalo gratis" para corregir datos sigue.
  ///
  /// Con `true` hay que declarar **anuncios: sí** en las tiendas (ver
  /// PUBLICAR.md). Para apagarlo otra vez basta con ponerlo a `false`.
  static const recomanatsActivos = true;

  static const correo = 'hola@lat41lab.com';

  /// Correo para pedir salir como destacado.
  static Uri correoDestacado({required String asunto, String? cuerpo}) =>
      Uri.parse('mailto:$correo'
          '?subject=${Uri.encodeComponent(asunto)}'
          '${cuerpo == null ? '' : '&body=${Uri.encodeComponent(cuerpo)}'}');

  /// Referencia del local para el enlace de pago de Stripe
  /// (`client_reference_id`): `node/123` → `node_123`.
  static String referencia(String osmId) => osmId.replaceAll('/', '_');
}

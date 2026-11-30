/// Enlaces para los dueños de locales ("Recomanat per Terrazeo"). El cobro
/// se hace en la web, fuera de la app: la app solo abre el navegador, tanto
/// en iPhone como en Android (normas de pago de App Store y Google Play).
class LocalesConfig {
  /// Interruptor de "Recomanat per Terrazeo" (locales destacados de pago).
  ///
  /// Con `false` la app no descarga `recomanats.json`, no enseña ningún
  /// local destacado (ni etiqueta, ni estrella, ni orden preferente, ni el
  /// filtro "Solo destacados") y no ofrece a los locales aparecer como
  /// destacados ("Aparece como Destacado" y "¿Tienes un local?"). El correo
  /// gratuito "Reclámalo gratis" para corregir datos sigue.
  ///
  /// Para reactivarlo basta con ponerlo a `true` (ver PUBLICAR.md: entonces
  /// hay que declarar anuncios en las tiendas).
  static const recomanatsActivos = false;

  static const correo = 'hola@lat41lab.com';

  /// Página para los locales en la web, en el idioma de la app.
  static Uri paginaLocales(String idioma) =>
      Uri.https('lat41lab.com', '/locals', {'lang': idioma});
}

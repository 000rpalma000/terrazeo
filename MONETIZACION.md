# Monetización: «Recomanat per Terrazeo» (destacados de pago)

Desde la 1.1.0 Terrazeo vende a los locales salir **destacados**:
**5 €/mes (IVA incluido)**, suscripción con Stripe, **sin pagos dentro de la
app**. Solo se ofrece en las ciudades con `venda_recomanats: true` en
`tool/datos/ciudades.json` (hoy, las 61 de España). Se apaga con
`LocalesConfig.recomanatsActivos = false` (`lib/config/locales_config.dart`).

## Qué ve el usuario

Un local destacado lleva estrella en el mapa, la etiqueta «Destacado» con el
aviso «Patrocinado · paga para aparecer destacado…», sale primero a igual
confort y hay un filtro «Solo destacados». **Nunca cambia el cálculo de sol,
sombra o viento.** La etiqueta es obligatoria: la normativa europea de
consumo exige decir cuándo un puesto en un listado está pagado.

## Cómo se vende (sin pagos en la app)

1. En la ficha de un local, «Aparece como Destacado» (o «¿Tienes un local?»
   en «Acerca de») **solo abre un correo** a hola@lat41lab.com con el nombre
   del local, su enlace de OpenStreetMap y la referencia (`node_123`).
2. Respondemos con las condiciones (`lat41lab.com/locals`) y el **enlace de
   pago personal** del local:
   ```sh
   cd cloudflare/recomanats
   npm run enlace -- node_123 --idioma es                  # modo de prueba
   npm run enlace -- node_123 --idioma es --real           # cobro real
   ```
   (los enlaces base de Stripe están en `cloudflare/recomanats/enlaces_pago.json`).
3. El local paga en Stripe. El webhook (`pagos.lat41lab.com`) lo **da de
   alta solo** en `recomanats.json` y la app lo enseña en menos de 1 hora.
4. **Bajas:** cada pago mensual amplía la fecha de fin. Si cancela (desde
   el portal de clientes de Stripe) o deja de pagar, sigue destacado hasta
   el final del mes pagado y luego deja de serlo solo.
5. Nombre, foto y texto del destacado se ponen a mano en `recomanats.json`.
   La foto tiene que estar en `https://data.lat41lab.com/…` (la app no
   carga fotos de otras webs, para que nadie más vea la IP de quien mira).

Detalles del Worker, los modos real y de prueba y cómo editar la lista a
mano: [`cloudflare/recomanats/README.md`](cloudflare/recomanats/README.md).

## Normas de Google Play y App Store

- **Qué se vende:** publicidad a negocios. No es contenido ni una función
  de la app para quien la usa, que no paga nada.
- **Google Play.** Su política de pagos obliga a usar Google Play Billing en
  las compras de contenido o funciones *dentro* de la app. Además, la
  sección 4 prohíbe llevar a los usuarios a otro medio de pago con «botones,
  enlaces, mensajes… u otras llamadas a la acción» dentro de la app. Por eso
  la app no enseña precios ni enlaces a páginas de pago: solo abre un
  correo, y el enlace de pago llega fuera de la app. La política permite
  comunicarse fuera de la app («Outside of your app, you are free to
  communicate with your users about alternative purchase options»).
- **App Store.** La norma 3.1.1 afecta a lo que se desbloquea dentro de la
  app. Por la misma razón, en iPhone tampoco hay enlaces de pago.
- **En las tiendas hay que declarar «Contiene anuncios: Sí»** (ver
  PUBLICAR.md) y, en Apple, revisar el estado de comerciante (*trader*) de
  la UE.
- No hay una línea de la política que hable expresamente de destacados
  vendidos a negocios. Si Google lo cuestiona en la revisión, la salida
  rápida es `recomanatsActivos = false` y una versión nueva.

## Antes de cobrar al primer local

- Alta de autónomo (o empresa) y facturas con IVA (Stripe Tax o facturas
  de Stripe Billing).
- Condiciones del servicio en `lat41lab.com/locals` (precio, qué incluye,
  baja). Ya están en la web.
- Stripe en **modo real**: producto de 5 €/mes, Payment Link real en
  `enlaces_pago.json`, webhook real apuntando a
  `https://pagos.lat41lab.com/stripe/webhook` (eventos
  `checkout.session.completed`, `invoice.paid`,
  `customer.subscription.updated`, `customer.subscription.deleted`) y su
  secreto en `STRIPE_WEBHOOK_SECRET_LIVE` (ya está puesto; si se rehace el
  webhook, hay que volver a ponerlo).

## Anuncios (AdMob): no se usan

El código antiguo con AdMob está en la rama `con-anuncios-admob`; la rama
`con-destacados` es una versión vieja de los destacados, sustituida por
esta. No hace falta ninguna de las dos.

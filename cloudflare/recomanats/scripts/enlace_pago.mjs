// Enlace de pago de Stripe para un local concreto: el Payment Link de la
// suscripción con ?client_reference_id=node_123, para que el webhook dé de
// alta ese local en cuanto pague (ver ../README.md).
//
//   npm run enlace -- node/123                # modo de prueba (por defecto)
//   npm run enlace -- node/123 --real         # cobro real
//   npm run enlace -- node/123 --correo bar@ejemplo.com --idioma ca
//
// La referencia también vale tal cual sale en el correo del local
// ("Referencia: node_123"). Los enlaces base están en ../enlaces_pago.json.
import { readFileSync } from "node:fs";

const args = process.argv.slice(2);
const opcion = (n) => {
  const i = args.indexOf(n);
  return i >= 0 ? args[i + 1] : undefined;
};
const real = args.includes("--real");
const local = args.find((a, i) => !a.startsWith("--") && !["--correo", "--idioma"].includes(args[i - 1]));

const ref = (local ?? "").replace("/", "_");
if (!/^(node|way|relation)_\d{1,15}$/.test(ref)) {
  console.error("Uso: npm run enlace -- node/123 [--real] [--correo x@y.com] [--idioma es|ca|en|fr|de|it]");
  process.exit(1);
}
const enlaces = JSON.parse(
  readFileSync(new URL("../enlaces_pago.json", import.meta.url), "utf8"));
const base = real ? enlaces.real : enlaces.prueba;
if (!base) {
  console.error(`Falta el enlace "${real ? "real" : "prueba"}" en enlaces_pago.json.`);
  process.exit(1);
}
if (!real && !base.includes("/test_")) {
  console.error('El enlace "prueba" no parece de modo de prueba (buy.stripe.com/test_…).');
  process.exit(1);
}
const url = new URL(base);
url.searchParams.set("client_reference_id", ref);
const correo = opcion("--correo");
if (correo) url.searchParams.set("prefilled_email", correo);
const idioma = opcion("--idioma");
if (idioma) url.searchParams.set("locale", idioma);
console.log(url.toString());
if (!real) console.error("(modo de prueba: tarjeta 4242 4242 4242 4242, cualquier fecha futura y CVC)");

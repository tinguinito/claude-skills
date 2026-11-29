/**
 * Plantilla de guion. Copiar a <proyecto>/demos/<nombre>.mjs y adaptar.
 * Cada guion vive EN EL REPO del proyecto: así el recorrido se regraba idéntico
 * cuando la app cambia, que es la razón de grabar con código y no a mano.
 */
export const config = {
  nombre: 'mi-demo',
  url: 'http://localhost:5173',
  perfil: 'escritorio',   // 'escritorio' (1600x1000) o 'movil' (500x990)
  // viewport: { width: 1552, height: 992 },  // opcional, manda sobre el perfil
  escala: 2,              // deviceScaleFactor: 2 = texto nítido
  tema: 'light',
  velocidad: 1.6,         // la misma que --speed de montar.sh: los rótulos se calculan para el video final
  // locale: 'es-CL', timezone: 'America/Santiago',  // valores por defecto, cámbialos a tu región
  // sincronia: true,     // marcador negro al inicio para una linea-de-tiempo.json exacta
};

export default async function guion(page, u) {
  await u.rotulo('Panel de control');
  await u.pausa(1200);

  await u.click('text=Ingresar');
  await u.esperar('[data-testid="dashboard"]');
  await u.scroll(600);
  await u.pausa(1000);

  await u.escribir('input[name="buscar"]', 'informe mensual');
  await u.pausa(800);

  await u.rotulo('Todo el historial en un solo lugar');
}

'use strict';

/**
 * Verifie l'etat de la connexion Hedera et affiche un JSON exploitable.
 * Code de sortie 0 si OK, 1 sinon.
 *
 *   npm run status
 */

const { loadConfig } = require('../src/config');
const hedera = require('../src/hedera');

async function main() {
  const config = loadConfig();
  const status = await hedera.getStatus(config);

  const output = {
    ...status,
    validation: config.validation,
  };

  console.log(JSON.stringify(output, null, 2));

  if (!status.ok) process.exitCode = 1;
}

main().catch((err) => {
  console.error(JSON.stringify({ ok: false, error: err.message }, null, 2));
  process.exitCode = 1;
});

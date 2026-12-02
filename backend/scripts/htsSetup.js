'use strict';

/**
 * Initialisation du Token Service (HTS) : collection NFT des vehicules.
 *
 *   npm run setup:hts                  -> affiche l'etat de la collection
 *   npm run setup:hts -- --create      -> cree la collection et ecrit
 *                                         HTS_TOKEN_ID dans backend/.env
 *
 * Necessite HEDERA_OPERATOR_ID / HEDERA_OPERATOR_KEY et un solde HBAR testnet.
 */

const fs = require('fs');
const path = require('path');

const { loadConfig, redactKey } = require('../src/config');
const hts = require('../src/hts');
const hedera = require('../src/hedera');

const ENV_PATH = path.resolve(__dirname, '..', '.env');

function parseArgs(argv) {
  return { create: argv.includes('--create') };
}

function saveTokenId(tokenId) {
  let env = '';
  try {
    env = fs.readFileSync(ENV_PATH, 'utf8');
  } catch {
    env = '# Backend AutoLedger - voir .env.example\n';
  }
  if (/^HTS_TOKEN_ID=/m.test(env)) {
    env = env.replace(/^HTS_TOKEN_ID=.*$/m, `HTS_TOKEN_ID=${tokenId}`);
  } else {
    env = `${env.trimEnd()}\n\n# Collection NFT des vehicules (HTS)\nHTS_TOKEN_ID=${tokenId}\n`;
  }
  fs.writeFileSync(ENV_PATH, env);
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const config = loadConfig();

  console.log('');
  console.log('=== AutoLedger - Hedera Token Service (HTS) ===');
  console.log(`Reseau    : ${config.network.label}`);
  console.log(`Operateur : ${config.hedera.operatorId || '(non configure)'}`);
  console.log(`Cle       : ${redactKey(config.hedera.operatorKey)}`);
  console.log(`Collection: ${config.hts.tokenId || '(non creee)'}`);
  console.log(`Auto-mint : ${config.hts.autoMint ? 'oui' : 'non'}`);
  console.log(`Ecritures : ${config.server.enableHtsApi ? 'autorisees' : 'ENABLE_HTS_API=false'}`);
  console.log('');

  if (config.validation.errors.length > 0) {
    console.error('Configuration invalide :');
    config.validation.errors.forEach((e) => console.error(`  - ${e}`));
    process.exitCode = 1;
    return;
  }

  if (!config.hedera.configured) {
    console.log("Hedera n'est pas configure. Renseignez HEDERA_OPERATOR_ID / HEDERA_OPERATOR_KEY dans .env.");
    return;
  }

  if (!args.create) {
    if (!config.hts.tokenId) {
      console.log('Aucune collection. Lancez :  npm run setup:hts -- --create');
      return;
    }
    try {
      const info = await hts.getCollectionInfo(config, config.hts.tokenId);
      console.log('Collection trouvee :');
      console.log(`  Nom       : ${info.name}`);
      console.log(`  Symbole   : ${info.symbol}`);
      console.log(`  Supply    : ${info.totalSupply}`);
  console.log(`  Tresor    : ${info.treasury}`);
      console.log(`  HashScan  : ${info.hashscanUrl}`);
    } catch (err) {
      console.log(`Lecture impossible : ${err.message}`);
    }
    return;
  }

  if (config.hts.tokenId) {
    console.log(`Collection deja existante (${config.hts.tokenId}). Supprimez HTS_TOKEN_ID du .env pour en creer une nouvelle.`);
    return;
  }

  console.log('Creation de la collection NFT...');
  const created = await hts.createNftCollection(config, {});
  console.log(`Collection creee : ${created.tokenId}`);
  console.log(`Transaction      : ${created.transactionId}`);
  console.log(`HashScan         : ${created.hashscanUrl}`);
  saveTokenId(created.tokenId);
  console.log(`HTS_TOKEN_ID ecrit dans ${ENV_PATH}`);
  console.log('');
  console.log('Puis, pour autoriser les ecritures HTS : activez ENABLE_HTS_API=true dans .env.');
}

main()
  .catch((err) => {
    console.error('Echec :', err.message);
    process.exitCode = 1;
  })
  .finally(() => {
    try {
      hedera.resetClient();
    } catch {
      /* ignore */
    }
  });

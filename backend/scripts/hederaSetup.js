'use strict';

/**
 * Script d'initialisation Hedera.
 *
 *   npm run setup:hedera                     -> verifie la configuration et le solde
 *   npm run setup:hedera -- --create-topic   -> cree le topic HCS et ecrit
 *                                               HEDERA_TOPIC_ID dans .env
 *   npm run setup:hedera -- --create-buyer [HBAR] -> cree le compte acheteur HSCS
 *                                               (HEDERA_BUYER_ID/_KEY dans .env)
 *   npm run setup:hedera -- --create-account [HBAR]  -> cree un compte applicatif
 *   npm run setup:hedera -- --save file.json -> sauvegarde les identifiants du compte cree
 *
 * Le compte operateur doit exister sur https://portal.hedera.com.
 * Ce script ne cree JAMAIS de compte "depuis rien" : Hedera exige un compte
 * deja finance pour payer la creation.
 */

const fs = require('fs');
const path = require('path');

const { loadConfig, redactKey } = require('../src/config');
const hedera = require('../src/hedera');

const ENV_PATH = path.resolve(__dirname, '..', '.env');

function parseArgs(argv) {
  const args = { createAccount: false, createTopic: false, createBuyer: false, balance: 20, buyerBalance: 20, save: null };
  for (let i = 0; i < argv.length; i += 1) {
    const a = argv[i];
    if (a === '--create-account') {
      args.createAccount = true;
      const next = argv[i + 1];
      if (next && /^\d+(\.\d+)?$/.test(next)) {
        args.balance = Number(next);
        i += 1;
      }
    } else if (a === '--create-buyer') {
      args.createBuyer = true;
      const next = argv[i + 1];
      if (next && /^\d+(\.\d+)?$/.test(next)) {
        args.buyerBalance = Number(next);
        i += 1;
      }
    } else if (a === '--create-topic') {
      args.createTopic = true;
    } else if (a === '--save') {
      args.save = argv[i + 1] || null;
      i += 1;
    }
  }
  return args;
}

/** Ecrit une valeur dans backend/.env (remplace si la cle existe deja). */
function saveEnvValue(key, value) {
  let env = '';
  try {
    env = fs.readFileSync(ENV_PATH, 'utf8');
  } catch {
    env = '# Backend AutoLedger - voir .env.example\n';
  }
  const line = `${key}=${value}`;
  if (new RegExp(`^${key}=`, 'm').test(env)) {
    env = env.replace(new RegExp(`^${key}=.*$`, 'm'), line);
  } else {
    env = `${env.trimEnd()}\n\n${line}\n`;
  }
  fs.writeFileSync(ENV_PATH, env);
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const config = loadConfig();

  console.log('');
  console.log('=== AutoLedger · configuration Hedera ===');
  console.log(`Fichier .env      : ${config.envExists ? config.envPath : 'ABSENT'}`);
  console.log(`Reseau            : ${config.network.label}`);
  console.log(`Operateur         : ${config.hedera.operatorId || '(non configure)'}`);
  console.log(`Cle (masquee)     : ${redactKey(config.hedera.operatorKey)}`);
  console.log('');

  if (config.validation.errors.length > 0) {
    console.error('Configuration invalide :');
    config.validation.errors.forEach((e) => console.error(`  ✖ ${e}`));
    process.exitCode = 1;
    return;
  }

  if (!config.hedera.configured) {
    console.log('Hedera n\'est pas encore configure.');
    console.log('');
    console.log('Etapes :');
    console.log('  1. Creez un compte Testnet gratuit sur https://portal.hedera.com');
    console.log('  2. Copiez "Account ID" (0.0.xxxxx) et la cle privee DER');
    console.log('  3. Dans backend/.env, renseignez :');
    console.log('       HEDERA_OPERATOR_ID=0.0.xxxxx');
    console.log('       HEDERA_OPERATOR_KEY=<cle privee>');
    console.log('  4. Relancez : npm run setup:hedera');
    console.log('');
    process.exitCode = 2;
    return;
  }

  const status = await hedera.getStatus(config);
  if (!status.ok) {
    console.error(`Connexion Hedera impossible : ${status.message}`);
    process.exitCode = 1;
    return;
  }

  console.log('Connexion Hedera : OK');
  console.log(`Solde operateur  : ${status.balanceHbar} HBAR`);
  console.log(`Noeud miroir     : ${status.mirrorNode.reachable ? 'joignable' : 'injoignable'}`);
  console.log(`HashScan         : ${status.hashscanAccountUrl}`);
  console.log('');

  if (!args.createAccount && !args.createTopic && !args.createBuyer) {
    console.log('Commandes disponibles :');
    console.log('  npm run setup:hedera -- --create-topic      (topic HCS pour la traçabilité)');
    console.log('  npm run setup:hedera -- --create-buyer 20   (compte acheteur HSCS, ecrit dans .env)');
    console.log('  npm run setup:hedera -- --create-account 20 (compte applicatif finance)');
    return;
  }

  if (args.createTopic) {
    if (config.hedera.topicId) {
      console.log(`Topic HCS deja existant : ${config.hedera.topicId}`);
      console.log('Pour en creer un nouveau, videz HEDERA_TOPIC_ID dans .env.');
    } else {
      console.log('Creation du topic HCS (traçabilité du cycle de vie)...');
      const topic = await hedera.createTopic(config, {
        memo: 'AutoLedger lifecycle (sales, services, NFT, payments)',
      });
      saveEnvValue('HEDERA_TOPIC_ID', topic.topicId);
      console.log(`  Topic ID    : ${topic.topicId}`);
      console.log(`  Transaction : ${topic.transactionId}`);
      console.log(`  HashScan    : ${topic.hashscanUrl}`);
      console.log(`  HEDERA_TOPIC_ID ecrit dans ${ENV_PATH}`);
    }
    console.log('');
  }

  if (args.createBuyer) {
    if (config.hedera.buyerId) {
      console.log(`Compte acheteur deja configure : ${config.hedera.buyerId}`);
      console.log('Pour en creer un nouveau, videz HEDERA_BUYER_ID dans .env.');
    } else {
      console.log(`Creation du compte acheteur HSCS (${args.buyerBalance} HBAR)...`);
      const buyer = await hedera.createAccount(config, {
        initialBalanceHbar: args.buyerBalance,
        memo: 'AutoLedger buyer account (HSCS buyCar)',
      });
      const buyerKey = buyer.privateKeyDer || buyer.privateKeyRaw;
      saveEnvValue('HEDERA_BUYER_ID', buyer.accountId);
      saveEnvValue('HEDERA_BUYER_KEY', buyerKey);
      console.log(`  Account ID  : ${buyer.accountId}`);
      console.log(`  Adresse EVM : ${buyer.evmAddress}`);
      console.log(`  Transaction : ${buyer.transactionId}`);
      console.log(`  HashScan    : ${buyer.hashscanUrl}`);
      console.log(`  HEDERA_BUYER_ID / HEDERA_BUYER_KEY ecrits dans ${ENV_PATH}`);
      console.log('  (cle privee jamais affichee : directement dans .env, hors Git)');
    }
    console.log('');
  }

  if (!args.createAccount) {
    return;
  }

  console.log(`Creation d'un compte applicatif (${args.balance} HBAR)...`);
  const account = await hedera.createAccount(config, {
    initialBalanceHbar: args.balance,
    memo: 'AutoLedger app account',
  });

  console.log('');
  console.log('Compte cree :');
  console.log(`  Account ID      : ${account.accountId}`);
  console.log(`  Adresse EVM     : ${account.evmAddress}`);
  console.log(`  Cle privee DER  : ${account.privateKeyDer}`);
  console.log(`  Cle privee brute: ${account.privateKeyRaw}`);
  console.log(`  Transaction     : ${account.transactionId}`);
  console.log(`  HashScan        : ${account.hashscanUrl}`);
  console.log('');
  console.log('⚠  Cette cle privee ne sera plus jamais affichee. Stockez-la maintenant.');
  console.log('⚠  Ne la mettez jamais dans le code Flutter ni dans un depot Git.');

  if (args.save) {
    const target = path.resolve(process.cwd(), args.save);
    fs.mkdirSync(path.dirname(target), { recursive: true });
    fs.writeFileSync(target, `${JSON.stringify(account, null, 2)}\n`, { mode: 0o600 });
    console.log(`Identifiants sauvegardes dans ${target} (droits restreints).`);
  }
}

main()
  .catch((err) => {
    console.error(`Echec : ${err.message}`);
    process.exitCode = 1;
  })
  .finally(() => {
    // Le client Hedera maintient la boucle d'events : on le ferme pour
    // que le process sorte proprement.
    try {
      hedera.resetClient();
    } catch {
      /* ignore */
    }
  });

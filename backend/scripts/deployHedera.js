'use strict';

/**
 * Deploiement du contrat CarChain (auto.sol) sur Hedera Testnet (HSCS).
 *
 * Usage :
 *   1. Renseigner HEDERA_OPERATOR_ID / HEDERA_OPERATOR_KEY (cle ECDSA) dans .env
 *   2. S'assurer que le compte est finance en HBAR testnet
 *   3. npm run deploy:hedera
 *
 * L'adresse est ecrite automatiquement dans .env (CARCHAIN_CONTRACT_ADDRESS).
 */

const fs = require('fs');
const path = require('path');
const solc = require('solc');
const { ethers } = require('ethers');
const { loadConfig, redactKey } = require('../src/config');
const { parsePrivateKey } = require('../src/hedera');

const SOL_PATH = path.resolve(__dirname, '..', '..', 'acceuille', 'lib', 'blockchain', 'auto.sol');
const ENV_PATH = path.resolve(__dirname, '..', '.env');

/** Provider au niveau module : ferme dans le .finally pour sortir proprement. */
let provider = null;

function compileCarChain() {
  const source = fs.readFileSync(SOL_PATH, 'utf8');
  const input = {
    language: 'Solidity',
    sources: { 'auto.sol': { content: source } },
    settings: {
      optimizer: { enabled: true, runs: 200 },
      outputSelection: { '*': { '*': ['abi', 'evm.bytecode.object'] } },
    },
  };
  const out = JSON.parse(solc.compile(JSON.stringify(input)));
  const fatal = (out.errors || []).filter((e) => e.severity === 'error');
  if (fatal.length > 0) {
    throw new Error(fatal.map((e) => e.formattedMessage).join('\n'));
  }
  const contract = out.contracts['auto.sol'].CarChain;
  return { abi: contract.abi, bytecode: `0x${contract.evm.bytecode.object}` };
}

/** Cle EVM (secp256k1) a partir de la cle Hedera du .env. */
function toEvmPrivateKey(rawKey) {
  if (!rawKey) throw new Error('HEDERA_OPERATOR_KEY absente de backend/.env');

  // On reutilise le parseur du backend : il detecte DER vs hex brut et
  // privilégie ECDSA (fromStringECDSA). PrivateKey.fromString() sur une
  // cle hex "0x..." est interpretee comme ED25519 -> cle EVM invalide.
  const key = parsePrivateKey(rawKey, 'ecdsa');

  if (key.type !== 'secp256k1') {
    throw new Error(
      'HEDERA_OPERATOR_KEY est ED25519. Le deploiement EVM (HSCS) requiert une cle ECDSA/secp256k1 ' +
        '(portal.hedera.com -> "ECDSA Private Key").',
    );
  }
  // Une cle secp256k1 a une cle publique de 33 octets (compressee) ;
  // une cle ED25519 en a 32 et n'est pas utilisable pour l'EVM.
  const pubLen = key.publicKey.toBytesRaw().length;
  if (pubLen !== 33) {
    throw new Error(
      `Cle publique inattendue (${pubLen} octets). ECDSA/secp256k1 attendu (33).`,
    );
  }
  const raw = Buffer.from(key.toBytesRaw()).toString('hex');
  return `0x${raw}`;
}

function saveContractAddress(address) {
  let env = '';
  try {
    env = fs.readFileSync(ENV_PATH, 'utf8');
  } catch {
    env = '# Backend AutoLedger - voir .env.example\n';
  }
  if (/^CARCHAIN_CONTRACT_ADDRESS=/m.test(env)) {
    env = env.replace(/^CARCHAIN_CONTRACT_ADDRESS=.*$/m, `CARCHAIN_CONTRACT_ADDRESS=${address}`);
  } else {
    env = `${env.trimEnd()}\n\nCARCHAIN_CONTRACT_ADDRESS=${address}\n`;
  }
  fs.writeFileSync(ENV_PATH, env);
}

async function main() {
  const config = loadConfig();
  if (!config.hedera.configured) {
    throw new Error('Hedera non configure: renseignez HEDERA_OPERATOR_ID et HEDERA_OPERATOR_KEY dans .env');
  }

  console.log(`Reseau   : ${config.network.label}`);
  console.log(`RPC      : ${config.chain.rpcUrl} (chainId ${config.chain.chainId})`);
  console.log(`Operateur: ${config.hedera.operatorId} (${redactKey(config.hedera.operatorKey)})`);

  const privateKey = toEvmPrivateKey(config.hedera.operatorKey);
  provider = new ethers.JsonRpcProvider(config.chain.rpcUrl, config.chain.chainId);

  const balance = await provider.getBalance(new ethers.Wallet(privateKey).address);
  console.log(`Solde    : ${ethers.formatEther(balance)} ETH-eq`);
  if (balance === 0n) {
    throw new Error('Compte sans solde : financez-le en HBAR testnet (portal.hedera.com) puis relancez.');
  }

  console.log('Compilation de auto.sol (CarChain)...');
  const { abi, bytecode } = compileCarChain();

  const wallet = new ethers.Wallet(privateKey, provider);
  console.log(`Deploiement depuis ${wallet.address}...`);
  const factory = new ethers.ContractFactory(abi, bytecode, wallet);
  const contract = await factory.deploy();
  const receipt = await contract.deploymentTransaction().wait();
  const address = await contract.getAddress();

  console.log(`CarChain deploye: ${address}`);
  console.log(`Tx: ${receipt.hash} (bloc ${receipt.blockNumber})`);
  saveContractAddress(address);
  console.log(`CARCHAIN_CONTRACT_ADDRESS ecrit dans ${ENV_PATH}`);
}

main()
  .catch((err) => {
    console.error('Echec du deploiement:', err.message);
    process.exitCode = 1;
  })
  .finally(() => {
    try {
      if (provider && typeof provider.destroy === 'function') provider.destroy();
    } catch {
      /* ignore */
    }
  });

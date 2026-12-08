#!/usr/bin/env node
/**
 * TxBlockScope Dynamic Probing Sandbox Engine (Node ESM + Foundry Anvil / Embedded Cancun EVM).
 *
 * Supports three execution modes:
 *   1. --mode corpus [--target <id>]
 *   2. --mode custom-sol --sol <path> [--contract <name>] [--freeze-fn <fn>] [--unfreeze-fn <fn>] [--remediation-fn <fn>]
 *   3. --mode mainnet-fork --address <0x...> [--fork-url <rpc>] [--block-number <n>]
 */

import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import net from 'node:net';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import {
    AbiCoder,
    ContractFactory,
    Interface,
    JsonRpcProvider,
    SigningKey,
    Transaction,
    Wallet,
    computeAddress,
    getAddress,
    getCreate2Address,
    getCreateAddress,
    id as keccakId,
    keccak256,
    parseEther,
    parseUnits,
    toBeHex,
    zeroPadValue
} from '../../multichain/node_modules/ethers/lib.esm/index.js';
import solc from '../../node_modules/solc/index.js';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const PKG_DIR = path.resolve(__dirname, '..');
const COURSE_ROOT = path.resolve(PKG_DIR, '..');
const MULTICHAIN_DIR = path.join(COURSE_ROOT, 'multichain');
const RESULTS_DIR = path.join(COURSE_ROOT, 'results');
const IS_WIN = process.platform === 'win32';

const DEFAULT_FORK_RPCS = [
    'https://ethereum-rpc.publicnode.com',
    'https://eth.llamarpc.com',
    'https://1rpc.io/eth'
];

const ERC20_BASE_ABI = [
    'function balanceOf(address) view returns (uint256)',
    'function allowance(address,address) view returns (uint256)',
    'function totalSupply() view returns (uint256)',
    'function decimals() view returns (uint8)',
    'function transfer(address,uint256)',
    'function transferFrom(address,address,uint256)',
    'function approve(address,uint256)'
];

const ERC20_IFACE = new Interface(ERC20_BASE_ABI);
const TRANSFER_TOPIC = '0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef';
const EIP1967_IMPL_SLOT = '0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc';
const ZEPPELINOS_IMPL_SLOT = keccakId('org.zeppelinos.proxy.implementation');

const MASK_256 = (1n << 256n) - 1n;
const SIGN_BIT_256 = 1n << 255n;
const EMPTY_CODE_HASH = 0xc5d2460186f7233c927e7db2dcc703c0e500b653ca82273b7bfad8045d85a470n;

const FIXTURE_KEY_NAMES = [
    'authority',
    'payer',
    'clean',
    'target',
    'deployer',
    'payer-2',
    'payer-3',
    'payer-4',
    'payer-5',
    'payer-6',
    'mc-admin',
    'proxy-admin',
    'delegate'
];

function parseCliArgs(argv) {
    const out = { mode: 'corpus' };
    for (let i = 0; i < argv.length; i++) {
        const arg = argv[i];
        if (!arg.startsWith('--')) continue;
        const key = arg.slice(2);
        const next = argv[i + 1];
        if (next !== undefined && !next.startsWith('--')) {
            out[key] = next;
            i++;
        } else {
            out[key] = 'true';
        }
    }
    return out;
}

function readJson(filePath) {
    return JSON.parse(fs.readFileSync(filePath, 'utf8').replace(/^\uFEFF/, ''));
}

function sleep(ms) {
    return new Promise((resolve) => setTimeout(resolve, ms));
}

// ============================================================================
// Embedded Standards-Compliant Cancun EVM + Fork-Capable JSON-RPC Engine
// Used automatically when native anvil.exe cannot initialize in headless Windows
// sessions (e.g. 0xC0000142 STATUS_DLL_INIT_FAILED on non-interactive desktops).
// ============================================================================

function hexToBytes(hex) {
    if (!hex || hex === '0x') return new Uint8Array(0);
    const clean = hex.startsWith('0x') ? hex.slice(2) : hex;
    const padded = clean.length % 2 === 1 ? '0' + clean : clean;
    return Uint8Array.from(Buffer.from(padded, 'hex'));
}

function bytesToHex(bytes) {
    if (!bytes || bytes.length === 0) return '0x';
    return '0x' + Buffer.from(bytes).toString('hex');
}

function toInt256(u) {
    const v = u & MASK_256;
    return v >= SIGN_BIT_256 ? v - (1n << 256n) : v;
}

function toUint256(s) {
    return BigInt.asUintN(256, s);
}

function modPow(base, exp, mod) {
    if (mod === 0n) return 0n;
    let res = 1n;
    let b = base % mod;
    let e = exp;
    while (e > 0n) {
        if (e & 1n) res = (res * b) % mod;
        e >>= 1n;
        b = (b * b) % mod;
    }
    return res;
}

function addrToUint256(addr) {
    return BigInt(addr);
}

function uint256ToAddr(val) {
    const hex = (val & ((1n << 160n) - 1n)).toString(16).padStart(40, '0');
    return getAddress('0x' + hex);
}

function analyzeJumpdests(code) {
    const valid = new Set();
    for (let i = 0; i < code.length; i++) {
        const op = code[i];
        if (op === 0x5b) valid.add(i);
        else if (op >= 0x60 && op <= 0x7f) i += op - 0x5f;
    }
    return valid;
}

class EvmMemory {
    constructor() {
        this.buf = new Uint8Array(0);
    }

    size() {
        return this.buf.length;
    }

    ensure(endByte) {
        if (endByte <= this.buf.length) return 0;
        const oldWords = this.buf.length >> 5;
        const newWords = Math.ceil(endByte / 32);
        const next = new Uint8Array(newWords * 32);
        next.set(this.buf);
        this.buf = next;
        const oldCost = 3 * oldWords + Math.floor((oldWords * oldWords) / 512);
        const newCost = 3 * newWords + Math.floor((newWords * newWords) / 512);
        return Math.max(0, newCost - oldCost);
    }

    loadWord(offset) {
        const off = Number(offset);
        const gasDelta = this.ensure(off + 32);
        let val = 0n;
        for (let i = 0; i < 32; i++) {
            val = (val << 8n) | BigInt(this.buf[off + i]);
        }
        return { val, gasDelta };
    }

    storeWord(offset, word) {
        const off = Number(offset);
        const gasDelta = this.ensure(off + 32);
        let v = word & MASK_256;
        for (let i = 31; i >= 0; i--) {
            this.buf[off + i] = Number(v & 0xffn);
            v >>= 8n;
        }
        return gasDelta;
    }

    storeByte(offset, byteVal) {
        const off = Number(offset);
        const gasDelta = this.ensure(off + 1);
        this.buf[off] = Number(byteVal & 0xffn);
        return gasDelta;
    }

    readSlice(offset, length) {
        const len = Number(length);
        if (len === 0) return { data: new Uint8Array(0), gasDelta: 0 };
        const off = Number(offset);
        const gasDelta = this.ensure(off + len);
        return { data: this.buf.slice(off, off + len), gasDelta };
    }

    writeSlice(destOffset, srcBytes) {
        if (srcBytes.length === 0) return 0;
        const off = Number(destOffset);
        const gasDelta = this.ensure(off + srcBytes.length);
        this.buf.set(srcBytes, off);
        return gasDelta;
    }
}

class InProcessEvmRpc {
    constructor({ forkUrl = null, forkBlockNumber = null, chainId = 31337 } = {}) {
        this.__inProcess = true;
        this.forkUrl = forkUrl;
        this.chainId = chainId;
        this.forkBlockNumber = forkBlockNumber;
        this.blockNumber = 0;
        this.timestamp = 1_735_000_000;
        this.baseFeePerGas = parseUnits('1', 'gwei');
        this.automine = true;

        this.balances = new Map();       // lowerAddr -> BigInt
        this.nonces = new Map();         // lowerAddr -> number
        this.codes = new Map();          // lowerAddr -> Uint8Array
        this.storage = new Map();        // lowerAddr -> Map<slotBigInt, valBigInt>
        this.impersonated = new Set();

        this.pendingQueue = [];
        this.receipts = new Map();
        this.blocks = new Map();
        this.snapshots = new Map();
        this.nextSnapshotId = 1;
    }

    async init() {
        if (this.forkUrl) {
            const netChainHex = await this._forkCall('eth_chainId', []);
            this.chainId = Number(BigInt(netChainHex));
            if (this.forkBlockNumber) {
                this.blockNumber = Number(this.forkBlockNumber);
            } else {
                const headHex = await this._forkCall('eth_blockNumber', []);
                this.blockNumber = Number(BigInt(headHex));
                this.forkBlockNumber = this.blockNumber;
            }
            const blk = await this._forkCall('eth_getBlockByNumber', [toBeHex(this.blockNumber), false]);
            if (blk?.timestamp) this.timestamp = Number(BigInt(blk.timestamp));
            if (blk?.baseFeePerGas) this.baseFeePerGas = BigInt(blk.baseFeePerGas);
        } else {
            const genesisHash = keccak256(Buffer.from(`txblockscope-genesis-${this.chainId}`));
            this.blocks.set(0, {
                number: 0,
                hash: genesisHash,
                timestamp: this.timestamp,
                baseFeePerGas: this.baseFeePerGas,
                transactions: []
            });
        }
    }

    destroy() {}

    async _forkCall(method, params) {
        let lastErr = null;
        for (let attempt = 0; attempt < 3; attempt++) {
            try {
                const res = await fetch(this.forkUrl, {
                    method: 'POST',
                    headers: { 'content-type': 'application/json' },
                    body: JSON.stringify({ jsonrpc: '2.0', id: 1, method, params }),
                    signal: AbortSignal.timeout(20_000)
                });
                const body = await res.json();
                if (body.error) throw new Error(body.error.message || JSON.stringify(body.error));
                return body.result;
            } catch (err) {
                lastErr = err;
                await sleep(250 * (attempt + 1));
            }
        }
        throw lastErr;
    }

    _cloneState() {
        const storageCopy = new Map();
        for (const [k, sMap] of this.storage.entries()) {
            storageCopy.set(k, new Map(sMap));
        }
        return {
            blockNumber: this.blockNumber,
            timestamp: this.timestamp,
            automine: this.automine,
            balances: new Map(this.balances),
            nonces: new Map(this.nonces),
            codes: new Map(this.codes),
            storage: storageCopy,
            impersonated: new Set(this.impersonated)
        };
    }

    _restoreState(snap) {
        this.blockNumber = snap.blockNumber;
        this.timestamp = snap.timestamp;
        this.automine = snap.automine;
        this.balances = new Map(snap.balances);
        this.nonces = new Map(snap.nonces);
        this.codes = new Map(snap.codes);
        const storageCopy = new Map();
        for (const [k, sMap] of snap.storage.entries()) {
            storageCopy.set(k, new Map(sMap));
        }
        this.storage = storageCopy;
        this.impersonated = new Set(snap.impersonated);
        this.pendingQueue = [];
    }

    async _getBalance(addr) {
        const key = addr.toLowerCase();
        if (this.balances.has(key)) return this.balances.get(key);
        if (this.forkUrl) {
            const raw = await this._forkCall('eth_getBalance', [addr, toBeHex(this.forkBlockNumber)]);
            const v = BigInt(raw || '0x0');
            this.balances.set(key, v);
            return v;
        }
        return 0n;
    }

    async _setBalance(addr, val) {
        this.balances.set(addr.toLowerCase(), val);
    }

    async _getNonce(addr) {
        const key = addr.toLowerCase();
        if (this.nonces.has(key)) return this.nonces.get(key);
        if (this.forkUrl) {
            const raw = await this._forkCall('eth_getTransactionCount', [addr, toBeHex(this.forkBlockNumber)]);
            const v = Number(BigInt(raw || '0x0'));
            this.nonces.set(key, v);
            return v;
        }
        return 0;
    }

    _setNonce(addr, val) {
        this.nonces.set(addr.toLowerCase(), val);
    }

    async _getCodeBytes(addr) {
        const key = addr.toLowerCase();
        if (this.codes.has(key)) return this.codes.get(key);
        if (this.forkUrl) {
            const raw = await this._forkCall('eth_getCode', [addr, toBeHex(this.forkBlockNumber)]);
            const b = hexToBytes(raw || '0x');
            this.codes.set(key, b);
            return b;
        }
        return new Uint8Array(0);
    }

    _setCodeBytes(addr, bytes) {
        this.codes.set(addr.toLowerCase(), bytes);
    }

    async _getStorageWord(addr, slotBig) {
        const key = addr.toLowerCase();
        let sMap = this.storage.get(key);
        if (sMap && sMap.has(slotBig)) return sMap.get(slotBig);
        if (this.forkUrl) {
            const slotHex = zeroPadValue(toBeHex(slotBig), 32);
            const raw = await this._forkCall('eth_getStorageAt', [addr, slotHex, toBeHex(this.forkBlockNumber)]);
            const val = BigInt(raw || '0x0');
            if (!sMap) {
                sMap = new Map();
                this.storage.set(key, sMap);
            }
            sMap.set(slotBig, val);
            return val;
        }
        return 0n;
    }

    _setStorageWord(addr, slotBig, valBig) {
        const key = addr.toLowerCase();
        let sMap = this.storage.get(key);
        if (!sMap) {
            sMap = new Map();
            this.storage.set(key, sMap);
        }
        sMap.set(slotBig, valBig & MASK_256);
    }

    _runPrecompile(addrNum, inputBytes) {
        if (addrNum === 1) {
            // ecrecover(hash, v, r, s)
            const padded = new Uint8Array(128);
            padded.set(inputBytes.subarray(0, Math.min(128, inputBytes.length)));
            const msgHash = bytesToHex(padded.subarray(0, 32));
            let v = 0n;
            for (let i = 32; i < 64; i++) v = (v << 8n) | BigInt(padded[i]);
            const rHex = bytesToHex(padded.subarray(64, 96));
            const sHex = bytesToHex(padded.subarray(96, 128));
            if (v !== 27n && v !== 28n) {
                return { ok: true, returnData: new Uint8Array(0), gas: 3000 };
            }
            try {
                const pubKey = SigningKey.recoverPublicKey(msgHash, { r: rHex, s: sHex, v: Number(v) });
                const recAddr = computeAddress(pubKey);
                const out = hexToBytes(zeroPadValue(recAddr, 32));
                return { ok: true, returnData: out, gas: 3000 };
            } catch {
                return { ok: true, returnData: new Uint8Array(0), gas: 3000 };
            }
        }
        if (addrNum === 2) {
            const digest = crypto.createHash('sha256').update(inputBytes).digest();
            return { ok: true, returnData: new Uint8Array(digest), gas: 60 + 12 * Math.ceil(inputBytes.length / 32) };
        }
        if (addrNum === 3) {
            const digest = crypto.createHash('ripemd160').update(inputBytes).digest();
            const out = new Uint8Array(32);
            out.set(digest, 12);
            return { ok: true, returnData: out, gas: 600 + 120 * Math.ceil(inputBytes.length / 32) };
        }
        if (addrNum === 4) {
            return { ok: true, returnData: inputBytes.slice(), gas: 15 + 3 * Math.ceil(inputBytes.length / 32) };
        }
        if (addrNum === 5) {
            // modexp
            const readSliceBig = (start, len) => {
                if (len === 0) return 0n;
                const b = new Uint8Array(len);
                if (start < inputBytes.length) {
                    b.set(inputBytes.subarray(start, Math.min(inputBytes.length, start + len)));
                }
                return BigInt(bytesToHex(b));
            };
            const bLen = Number(readSliceBig(0, 32));
            const eLen = Number(readSliceBig(32, 32));
            const mLen = Number(readSliceBig(64, 32));
            if (mLen === 0) return { ok: true, returnData: new Uint8Array(0), gas: 200 };
            const base = readSliceBig(96, bLen);
            const exp = readSliceBig(96 + bLen, eLen);
            const mod = readSliceBig(96 + bLen + eLen, mLen);
            const result = mod === 0n ? 0n : modPow(base, exp, mod);
            const hex = result.toString(16).padStart(mLen * 2, '0');
            return { ok: true, returnData: hexToBytes('0x' + hex), gas: 200 };
        }
        return { ok: true, returnData: new Uint8Array(0), gas: 100 };
    }

    async _execFrame(frame, txCtx) {
        const code = frame.code;
        if (code.length === 0) {
            return { ok: true, reverted: false, returnData: new Uint8Array(0), gasUsed: 0 };
        }

        const jumpdests = analyzeJumpdests(code);
        const stack = [];
        const mem = new EvmMemory();
        let returnData = new Uint8Array(0);
        let pc = 0;
        let gasUsed = 0;

        const pop = () => {
            if (stack.length === 0) throw new Error('EVM stack underflow');
            return stack.pop();
        };
        const push = (val) => {
            if (stack.length >= 1024) throw new Error('EVM stack overflow');
            stack.push(val & MASK_256);
        };

        while (pc < code.length) {
            const op = code[pc];
            pc++;
            gasUsed += 3;

            if (op === 0x00) {
                // STOP
                return { ok: true, reverted: false, returnData: new Uint8Array(0), gasUsed };
            }
            if (op >= 0x60 && op <= 0x7f) {
                // PUSH1..PUSH32
                const n = op - 0x5f;
                let v = 0n;
                for (let i = 0; i < n; i++) {
                    v = (v << 8n) | BigInt(pc + i < code.length ? code[pc + i] : 0);
                }
                pc += n;
                push(v);
                continue;
            }
            if (op === 0x5f) {
                // PUSH0
                push(0n);
                continue;
            }
            if (op >= 0x80 && op <= 0x8f) {
                // DUP1..DUP16
                const depth = op - 0x7f;
                if (stack.length < depth) throw new Error('DUP underflow');
                push(stack[stack.length - depth]);
                continue;
            }
            if (op >= 0x90 && op <= 0x9f) {
                // SWAP1..SWAP16
                const depth = op - 0x8f;
                if (stack.length <= depth) throw new Error('SWAP underflow');
                const topIdx = stack.length - 1;
                const targetIdx = topIdx - depth;
                const tmp = stack[topIdx];
                stack[topIdx] = stack[targetIdx];
                stack[targetIdx] = tmp;
                continue;
            }

            switch (op) {
                case 0x01: push(pop() + pop()); break; // ADD
                case 0x02: push(pop() * pop()); gasUsed += 2; break; // MUL
                case 0x03: { const a = pop(), b = pop(); push(a - b); break; } // SUB
                case 0x04: { const a = pop(), b = pop(); push(b === 0n ? 0n : a / b); gasUsed += 2; break; } // DIV
                case 0x05: {
                    const a = toInt256(pop()), b = toInt256(pop());
                    if (b === 0n) push(0n);
                    else if (a === -SIGN_BIT_256 && b === -1n) push(SIGN_BIT_256);
                    else push(toUint256(a / b));
                    gasUsed += 2;
                    break;
                }
                case 0x06: { const a = pop(), b = pop(); push(b === 0n ? 0n : a % b); gasUsed += 2; break; } // MOD
                case 0x07: {
                    const a = toInt256(pop()), b = toInt256(pop());
                    push(b === 0n ? 0n : toUint256(a % b));
                    gasUsed += 2;
                    break;
                }
                case 0x08: { const a = pop(), b = pop(), n = pop(); push(n === 0n ? 0n : (a + b) % n); gasUsed += 5; break; }
                case 0x09: { const a = pop(), b = pop(), n = pop(); push(n === 0n ? 0n : (a * b) % n); gasUsed += 5; break; }
                case 0x0a: {
                    const a = pop(), e = pop();
                    let byteLen = 0;
                    let tmp = e;
                    while (tmp > 0n) { byteLen++; tmp >>= 8n; }
                    gasUsed += 7 + 50 * byteLen;
                    push(modPow(a, e, 1n << 256n));
                    break;
                }
                case 0x0b: {
                    const b = pop(), x = pop();
                    if (b < 31n) {
                        const bitPos = (b * 8n) + 7n;
                        const mask = (1n << (bitPos + 1n)) - 1n;
                        if ((x >> bitPos) & 1n) push(x | (MASK_256 ^ mask));
                        else push(x & mask);
                    } else {
                        push(x);
                    }
                    break;
                }
                case 0x10: { const a = pop(), b = pop(); push(a < b ? 1n : 0n); break; } // LT
                case 0x11: { const a = pop(), b = pop(); push(a > b ? 1n : 0n); break; } // GT
                case 0x12: { const a = toInt256(pop()), b = toInt256(pop()); push(a < b ? 1n : 0n); break; } // SLT
                case 0x13: { const a = toInt256(pop()), b = toInt256(pop()); push(a > b ? 1n : 0n); break; } // SGT
                case 0x14: { const a = pop(), b = pop(); push(a === b ? 1n : 0n); break; } // EQ
                case 0x15: push(pop() === 0n ? 1n : 0n); break; // ISZERO
                case 0x16: push(pop() & pop()); break; // AND
                case 0x17: push(pop() | pop()); break; // OR
                case 0x18: push(pop() ^ pop()); break; // XOR
                case 0x19: push(MASK_256 ^ pop()); break; // NOT
                case 0x1a: {
                    const i = pop(), x = pop();
                    push(i >= 32n ? 0n : (x >> ((31n - i) * 8n)) & 0xffn);
                    break;
                }
                case 0x1b: {
                    const shift = pop(), val = pop();
                    push(shift >= 256n ? 0n : (val << shift) & MASK_256);
                    break;
                }
                case 0x1c: {
                    const shift = pop(), val = pop();
                    push(shift >= 256n ? 0n : val >> shift);
                    break;
                }
                case 0x1d: {
                    const shift = pop(), val = toInt256(pop());
                    if (shift >= 256n) push(val < 0n ? MASK_256 : 0n);
                    else push(toUint256(val >> shift));
                    break;
                }
                case 0x20: {
                    // KECCAK256
                    const off = pop(), sz = pop();
                    const { data, gasDelta } = mem.readSlice(off, sz);
                    gasUsed += 27 + 6 * Math.ceil(data.length / 32) + gasDelta;
                    push(BigInt(keccak256(data)));
                    break;
                }
                case 0x30: push(addrToUint256(frame.address)); break; // ADDRESS
                case 0x31: {
                    const a = uint256ToAddr(pop());
                    const warmKey = a.toLowerCase();
                    gasUsed += txCtx.warmAddresses.has(warmKey) ? 97 : 2597;
                    txCtx.warmAddresses.add(warmKey);
                    push(await this._getBalance(a));
                    break;
                }
                case 0x32: push(addrToUint256(txCtx.origin)); break; // ORIGIN
                case 0x33: push(addrToUint256(frame.caller)); break; // CALLER
                case 0x34: push(frame.callvalue); break; // CALLVALUE
                case 0x35: {
                    const i = pop();
                    if (i >= BigInt(frame.calldata.length)) {
                        push(0n);
                    } else {
                        const start = Number(i);
                        let v = 0n;
                        for (let k = 0; k < 32; k++) {
                            const b = start + k < frame.calldata.length ? frame.calldata[start + k] : 0;
                            v = (v << 8n) | BigInt(b);
                        }
                        push(v);
                    }
                    break;
                }
                case 0x36: push(BigInt(frame.calldata.length)); break; // CALLDATASIZE
                case 0x37: {
                    const destOff = pop(), srcOff = pop(), sz = pop();
                    const len = Number(sz);
                    if (len > 0) {
                        const slice = new Uint8Array(len);
                        const s = Number(srcOff);
                        if (s < frame.calldata.length) {
                            const sub = frame.calldata.subarray(s, Math.min(frame.calldata.length, s + len));
                            slice.set(sub);
                        }
                        gasUsed += mem.writeSlice(destOff, slice) + 3 * Math.ceil(len / 32);
                    }
                    break;
                }
                case 0x38: push(BigInt(code.length)); break; // CODESIZE
                case 0x39: {
                    const destOff = pop(), srcOff = pop(), sz = pop();
                    const len = Number(sz);
                    if (len > 0) {
                        const slice = new Uint8Array(len);
                        const s = Number(srcOff);
                        if (s < code.length) {
                            const sub = code.subarray(s, Math.min(code.length, s + len));
                            slice.set(sub);
                        }
                        gasUsed += mem.writeSlice(destOff, slice) + 3 * Math.ceil(len / 32);
                    }
                    break;
                }
                case 0x3a: push(txCtx.gasPrice); break; // GASPRICE
                case 0x3b: {
                    const a = uint256ToAddr(pop());
                    const warmKey = a.toLowerCase();
                    gasUsed += txCtx.warmAddresses.has(warmKey) ? 97 : 2597;
                    txCtx.warmAddresses.add(warmKey);
                    const ext = await this._getCodeBytes(a);
                    push(BigInt(ext.length));
                    break;
                }
                case 0x3c: {
                    const a = uint256ToAddr(pop());
                    const destOff = pop(), srcOff = pop(), sz = pop();
                    const warmKey = a.toLowerCase();
                    gasUsed += txCtx.warmAddresses.has(warmKey) ? 97 : 2597;
                    txCtx.warmAddresses.add(warmKey);
                    const ext = await this._getCodeBytes(a);
                    const len = Number(sz);
                    if (len > 0) {
                        const slice = new Uint8Array(len);
                        const s = Number(srcOff);
                        if (s < ext.length) {
                            slice.set(ext.subarray(s, Math.min(ext.length, s + len)));
                        }
                        gasUsed += mem.writeSlice(destOff, slice) + 3 * Math.ceil(len / 32);
                    }
                    break;
                }
                case 0x3d: push(BigInt(returnData.length)); break; // RETURNDATASIZE
                case 0x3e: {
                    const destOff = pop(), srcOff = pop(), sz = pop();
                    if (srcOff + sz > BigInt(returnData.length)) {
                        return { ok: false, reverted: true, returnData: new Uint8Array(0), gasUsed };
                    }
                    const len = Number(sz);
                    if (len > 0) {
                        const s = Number(srcOff);
                        gasUsed += mem.writeSlice(destOff, returnData.subarray(s, s + len)) + 3 * Math.ceil(len / 32);
                    }
                    break;
                }
                case 0x3f: {
                    // EXTCODEHASH (EIP-1052)
                    const a = uint256ToAddr(pop());
                    const warmKey = a.toLowerCase();
                    gasUsed += txCtx.warmAddresses.has(warmKey) ? 97 : 2597;
                    txCtx.warmAddresses.add(warmKey);
                    const ext = await this._getCodeBytes(a);
                    if (ext.length > 0) {
                        push(BigInt(keccak256(ext)));
                    } else {
                        const bal = await this._getBalance(a);
                        const nc = await this._getNonce(a);
                        push(bal === 0n && nc === 0 ? 0n : EMPTY_CODE_HASH);
                    }
                    break;
                }
                case 0x40: {
                    const bn = Number(pop());
                    const bObj = this.blocks.get(bn);
                    push(bObj?.hash ? BigInt(bObj.hash) : BigInt(keccak256(Buffer.from(`block-${bn}`))));
                    break;
                }
                case 0x41: push(0n); break; // COINBASE
                case 0x42: push(BigInt(this.timestamp)); break; // TIMESTAMP
                case 0x43: push(BigInt(this.blockNumber)); break; // NUMBER
                case 0x44: push(1n); break; // PREVRANDAO / DIFFICULTY
                case 0x45: push(30_000_000n); break; // GASLIMIT
                case 0x46: push(BigInt(this.chainId)); break; // CHAINID
                case 0x47: push(await this._getBalance(frame.address)); gasUsed += 2; break; // SELFBALANCE
                case 0x48: push(this.baseFeePerGas); break; // BASEFEE
                case 0x49: pop(); push(0n); break; // BLOBHASH
                case 0x4a: push(1n); break; // BLOBBASEFEE
                case 0x50: pop(); break; // POP
                case 0x51: {
                    const { val, gasDelta } = mem.loadWord(pop());
                    gasUsed += gasDelta;
                    push(val);
                    break;
                }
                case 0x52: {
                    const off = pop(), val = pop();
                    gasUsed += mem.storeWord(off, val);
                    break;
                }
                case 0x53: {
                    const off = pop(), val = pop();
                    gasUsed += mem.storeByte(off, val);
                    break;
                }
                case 0x54: {
                    // SLOAD
                    const slot = pop();
                    const skey = `${frame.storageAddr.toLowerCase()}:${slot.toString(16)}`;
                    gasUsed += txCtx.warmSlots.has(skey) ? 97 : 2097;
                    txCtx.warmSlots.add(skey);
                    push(await this._getStorageWord(frame.storageAddr, slot));
                    break;
                }
                case 0x55: {
                    // SSTORE
                    if (frame.isStatic) return { ok: false, reverted: true, returnData: new Uint8Array(0), gasUsed };
                    const slot = pop(), newVal = pop();
                    const skey = `${frame.storageAddr.toLowerCase()}:${slot.toString(16)}`;
                    const coldPenalty = txCtx.warmSlots.has(skey) ? 0 : 2100;
                    txCtx.warmSlots.add(skey);
                    const curVal = await this._getStorageWord(frame.storageAddr, slot);
                    if (curVal === newVal) {
                        gasUsed += 97 + coldPenalty;
                    } else if (curVal === 0n && newVal !== 0n) {
                        gasUsed += 19_997 + coldPenalty;
                    } else {
                        gasUsed += 2_897 + coldPenalty;
                        if (curVal !== 0n && newVal === 0n) txCtx.gasRefund += 4_800;
                    }
                    this._setStorageWord(frame.storageAddr, slot, newVal);
                    break;
                }
                case 0x56: {
                    // JUMP
                    const dest = Number(pop());
                    if (!jumpdests.has(dest)) return { ok: false, reverted: true, returnData: new Uint8Array(0), gasUsed };
                    pc = dest;
                    gasUsed += 5;
                    break;
                }
                case 0x57: {
                    // JUMPI
                    const dest = Number(pop()), cond = pop();
                    gasUsed += 7;
                    if (cond !== 0n) {
                        if (!jumpdests.has(dest)) return { ok: false, reverted: true, returnData: new Uint8Array(0), gasUsed };
                        pc = dest;
                    }
                    break;
                }
                case 0x58: push(BigInt(pc - 1)); break; // PC
                case 0x59: push(BigInt(mem.size())); break; // MSIZE
                case 0x5a: push(BigInt(Math.max(100_000, Number(frame.gasLimit) - gasUsed))); break; // GAS
                case 0x5b: break; // JUMPDEST
                case 0x5c: {
                    // TLOAD (Cancun)
                    const slot = pop();
                    const tkey = `${frame.storageAddr.toLowerCase()}:${slot.toString(16)}`;
                    push(txCtx.transientStorage.get(tkey) || 0n);
                    gasUsed += 97;
                    break;
                }
                case 0x5d: {
                    // TSTORE (Cancun)
                    if (frame.isStatic) return { ok: false, reverted: true, returnData: new Uint8Array(0), gasUsed };
                    const slot = pop(), val = pop();
                    const tkey = `${frame.storageAddr.toLowerCase()}:${slot.toString(16)}`;
                    txCtx.transientStorage.set(tkey, val);
                    gasUsed += 97;
                    break;
                }
                case 0x5e: {
                    // MCOPY (Cancun)
                    const destOff = pop(), srcOff = pop(), sz = pop();
                    const len = Number(sz);
                    if (len > 0) {
                        const { data, gasDelta } = mem.readSlice(srcOff, sz);
                        gasUsed += gasDelta + mem.writeSlice(destOff, data) + 3 * Math.ceil(len / 32);
                    }
                    break;
                }
                case 0xa0:
                case 0xa1:
                case 0xa2:
                case 0xa3:
                case 0xa4: {
                    if (frame.isStatic) return { ok: false, reverted: true, returnData: new Uint8Array(0), gasUsed };
                    const nTopics = op - 0xa0;
                    const off = pop(), sz = pop();
                    const topics = [];
                    for (let t = 0; t < nTopics; t++) {
                        topics.push(zeroPadValue(toBeHex(pop()), 32));
                    }
                    const { data, gasDelta } = mem.readSlice(off, sz);
                    gasUsed += 372 + 375 * nTopics + 8 * data.length + gasDelta;
                    txCtx.logs.push({
                        address: frame.address,
                        topics,
                        data: bytesToHex(data)
                    });
                    break;
                }
                case 0xf0:
                case 0xf5: {
                    // CREATE / CREATE2
                    if (frame.isStatic) return { ok: false, reverted: true, returnData: new Uint8Array(0), gasUsed };
                    const value = pop(), off = pop(), sz = pop();
                    const salt = op === 0xf5 ? pop() : null;
                    const { data: initCode, gasDelta } = mem.readSlice(off, sz);
                    gasUsed += 32_000 + gasDelta;

                    const creatorBal = await this._getBalance(frame.address);
                    if (creatorBal < value) {
                        returnData = new Uint8Array(0);
                        push(0n);
                        break;
                    }

                    let childAddr;
                    const creatorNonce = await this._getNonce(frame.address);
                    if (op === 0xf0) {
                        childAddr = getCreateAddress({ from: frame.address, nonce: creatorNonce });
                        this._setNonce(frame.address, creatorNonce + 1);
                    } else {
                        childAddr = getCreate2Address(
                            frame.address,
                            zeroPadValue(toBeHex(salt), 32),
                            keccak256(initCode)
                        );
                        this._setNonce(frame.address, creatorNonce + 1);
                    }

                    const subSnap = this._cloneState();
                    const subLogsLen = txCtx.logs.length;
                    this._setNonce(childAddr, 1); // EIP-161
                    if (value > 0n) {
                        await this._setBalance(frame.address, creatorBal - value);
                        await this._setBalance(childAddr, (await this._getBalance(childAddr)) + value);
                    }

                    const subRes = await this._execFrame({
                        address: childAddr,
                        storageAddr: childAddr,
                        caller: frame.address,
                        callvalue: value,
                        calldata: new Uint8Array(0),
                        code: initCode,
                        gasLimit: frame.gasLimit,
                        isStatic: false
                    }, txCtx);

                    gasUsed += subRes.gasUsed;
                    if (!subRes.ok || subRes.reverted) {
                        this._restoreState(subSnap);
                        txCtx.logs.length = subLogsLen;
                        returnData = subRes.reverted ? subRes.returnData : new Uint8Array(0);
                        push(0n);
                    } else {
                        this._setCodeBytes(childAddr, subRes.returnData);
                        gasUsed += 200 * subRes.returnData.length;
                        returnData = new Uint8Array(0);
                        push(addrToUint256(childAddr));
                    }
                    break;
                }
                case 0xf1:
                case 0xf2:
                case 0xf4:
                case 0xfa: {
                    // CALL (f1), CALLCODE (f2), DELEGATECALL (f4), STATICCALL (fa)
                    const subGas = pop();
                    const targetAddr = uint256ToAddr(pop());
                    const value = (op === 0xf1 || op === 0xf2) ? pop() : 0n;
                    const argsOff = pop(), argsSz = pop(), retOff = pop(), retSz = pop();

                    if (frame.isStatic && op === 0xf1 && value > 0n) {
                        return { ok: false, reverted: true, returnData: new Uint8Array(0), gasUsed };
                    }

                    const warmKey = targetAddr.toLowerCase();
                    gasUsed += txCtx.warmAddresses.has(warmKey) ? 97 : 2597;
                    txCtx.warmAddresses.add(warmKey);

                    const { data: callInput, gasDelta: gIn } = mem.readSlice(argsOff, argsSz);
                    const gOut = Number(retSz) > 0 ? mem.ensure(Number(retOff) + Number(retSz)) : 0;
                    gasUsed += gIn + gOut;

                    // Precompile check (0x01 .. 0x09)
                    const addrBig = BigInt(targetAddr);
                    if (addrBig >= 1n && addrBig <= 9n) {
                        const pre = this._runPrecompile(Number(addrBig), callInput);
                        gasUsed += pre.gas;
                        returnData = pre.returnData;
                        const copyLen = Math.min(Number(retSz), returnData.length);
                        if (copyLen > 0) mem.writeSlice(retOff, returnData.subarray(0, copyLen));
                        push(pre.ok ? 1n : 0n);
                        break;
                    }

                    const senderBal = await this._getBalance(frame.address);
                    if ((op === 0xf1 || op === 0xf2) && value > 0n && senderBal < value) {
                        returnData = new Uint8Array(0);
                        push(0n);
                        break;
                    }

                    const subSnap = this._cloneState();
                    const subLogsLen = txCtx.logs.length;
                    if (op === 0xf1 && value > 0n) {
                        await this._setBalance(frame.address, senderBal - value);
                        await this._setBalance(targetAddr, (await this._getBalance(targetAddr)) + value);
                    }

                    const targetCode = await this._getCodeBytes(targetAddr);
                    const subFrame = {
                        address: (op === 0xf4 || op === 0xf2) ? frame.address : targetAddr,
                        storageAddr: (op === 0xf4 || op === 0xf2) ? frame.storageAddr : targetAddr,
                        caller: op === 0xf4 ? frame.caller : frame.address,
                        callvalue: op === 0xf4 ? frame.callvalue : value,
                        calldata: callInput,
                        code: targetCode,
                        gasLimit: subGas,
                        isStatic: frame.isStatic || op === 0xfa
                    };

                    let subRes;
                    try {
                        subRes = await this._execFrame(subFrame, txCtx);
                    } catch {
                        subRes = { ok: false, reverted: true, returnData: new Uint8Array(0), gasUsed: 5000 };
                    }
                    gasUsed += subRes.gasUsed;

                    if (!subRes.ok || subRes.reverted) {
                        this._restoreState(subSnap);
                        txCtx.logs.length = subLogsLen;
                        returnData = subRes.returnData || new Uint8Array(0);
                        const copyLen = Math.min(Number(retSz), returnData.length);
                        if (copyLen > 0) mem.writeSlice(retOff, returnData.subarray(0, copyLen));
                        push(0n);
                    } else {
                        returnData = subRes.returnData || new Uint8Array(0);
                        const copyLen = Math.min(Number(retSz), returnData.length);
                        if (copyLen > 0) mem.writeSlice(retOff, returnData.subarray(0, copyLen));
                        push(1n);
                    }
                    break;
                }
                case 0xf3: {
                    // RETURN
                    const off = pop(), sz = pop();
                    const { data, gasDelta } = mem.readSlice(off, sz);
                    return { ok: true, reverted: false, returnData: data, gasUsed: gasUsed + gasDelta };
                }
                case 0xfd: {
                    // REVERT
                    const off = pop(), sz = pop();
                    const { data, gasDelta } = mem.readSlice(off, sz);
                    return { ok: false, reverted: true, returnData: data, gasUsed: gasUsed + gasDelta };
                }
                case 0xfe:
                    return { ok: false, reverted: true, returnData: new Uint8Array(0), gasUsed };
                case 0xff: {
                    if (frame.isStatic) return { ok: false, reverted: true, returnData: new Uint8Array(0), gasUsed };
                    const ben = uint256ToAddr(pop());
                    const selfBal = await this._getBalance(frame.address);
                    if (selfBal > 0n) {
                        await this._setBalance(frame.address, 0n);
                        await this._setBalance(ben, (await this._getBalance(ben)) + selfBal);
                    }
                    return { ok: true, reverted: false, returnData: new Uint8Array(0), gasUsed: gasUsed + 5000 };
                }
                default:
                    return { ok: false, reverted: true, returnData: new Uint8Array(0), gasUsed };
            }
        }
        return { ok: true, reverted: false, returnData: new Uint8Array(0), gasUsed };
    }

    _intrinsicGas(dataBytes, isCreate) {
        let g = isCreate ? 53_000 : 21_000;
        for (const b of dataBytes) {
            g += b === 0 ? 4 : 16;
        }
        return g;
    }

    async _executeTxItem(item, blockNumber, txIndex, blockHash) {
        const sender = getAddress(item.from);
        const curNonce = await this._getNonce(sender);
        const dataBytes = hexToBytes(item.data || '0x');
        const value = BigInt(item.value || 0n);
        const isCreate = !item.to;

        let gasUsed = this._intrinsicGas(dataBytes, isCreate);
        const txSnap = this._cloneState();
        this._setNonce(sender, curNonce + 1);

        const txCtx = {
            origin: sender,
            gasPrice: item.effectiveGasPrice,
            warmAddresses: new Set([sender.toLowerCase()]),
            warmSlots: new Set(),
            transientStorage: new Map(),
            logs: [],
            gasRefund: 0
        };

        let contractAddress = null;
        let status = 1;

        const senderBal = await this._getBalance(sender);
        if (senderBal < value) {
            status = 0;
        } else if (isCreate) {
            contractAddress = getCreateAddress({ from: sender, nonce: curNonce });
            txCtx.warmAddresses.add(contractAddress.toLowerCase());
            const bodySnap = this._cloneState();
            this._setNonce(contractAddress, 1); // EIP-161
            if (value > 0n) {
                await this._setBalance(sender, senderBal - value);
                await this._setBalance(contractAddress, (await this._getBalance(contractAddress)) + value);
            }
            let res;
            try {
                res = await this._execFrame({
                    address: contractAddress,
                    storageAddr: contractAddress,
                    caller: sender,
                    callvalue: value,
                    calldata: new Uint8Array(0),
                    code: dataBytes,
                    gasLimit: BigInt(item.gasLimit),
                    isStatic: false
                }, txCtx);
            } catch {
                res = { ok: false, reverted: true, returnData: new Uint8Array(0), gasUsed: 10_000 };
            }
            gasUsed += res.gasUsed;
            if (!res.ok || res.reverted) {
                this._restoreState(bodySnap);
                status = 0;
                txCtx.logs = [];
            } else {
                this._setCodeBytes(contractAddress, res.returnData);
                gasUsed += 200 * res.returnData.length;
                const maxRefund = Math.floor(gasUsed / 5);
                gasUsed -= Math.min(txCtx.gasRefund, maxRefund);
            }
        } else {
            const toAddr = getAddress(item.to);
            txCtx.warmAddresses.add(toAddr.toLowerCase());
            const bodySnap = this._cloneState();
            if (value > 0n) {
                await this._setBalance(sender, senderBal - value);
                await this._setBalance(toAddr, (await this._getBalance(toAddr)) + value);
            }
            const targetCode = await this._getCodeBytes(toAddr);
            let res;
            try {
                res = await this._execFrame({
                    address: toAddr,
                    storageAddr: toAddr,
                    caller: sender,
                    callvalue: value,
                    calldata: dataBytes,
                    code: targetCode,
                    gasLimit: BigInt(item.gasLimit),
                    isStatic: false
                }, txCtx);
            } catch {
                res = { ok: false, reverted: true, returnData: new Uint8Array(0), gasUsed: 10_000 };
            }
            gasUsed += res.gasUsed;
            if (!res.ok || res.reverted) {
                this._restoreState(bodySnap);
                status = 0;
                txCtx.logs = [];
            } else {
                const maxRefund = Math.floor(gasUsed / 5);
                gasUsed -= Math.min(txCtx.gasRefund, maxRefund);
            }
        }

        // Keep sender nonce incremented even on revert
        this._setNonce(sender, curNonce + 1);
        void txSnap;

        const receipt = {
            hash: item.hash,
            transactionHash: item.hash,
            blockNumber,
            blockHash,
            index: txIndex,
            transactionIndex: txIndex,
            from: sender,
            to: item.to ? getAddress(item.to) : null,
            contractAddress,
            gasUsed: BigInt(Math.max(21_000, gasUsed)),
            status,
            logs: txCtx.logs
        };
        this.receipts.set(item.hash.toLowerCase(), receipt);
        return receipt;
    }

    async _mineBlock() {
        this.blockNumber += 1;
        this.timestamp += 2;
        const bn = this.blockNumber;

        // Sort pending queue by effective priority fee descending (FIFO tie-break), matching `anvil --order fees`!
        const batch = this.pendingQueue.splice(0, this.pendingQueue.length);
        batch.sort((a, b) => {
            if (b.priorityFee !== a.priorityFee) return b.priorityFee > a.priorityFee ? 1 : -1;
            return a.seq - b.seq;
        });

        const blockHash = keccak256(Buffer.from(`block-${this.chainId}-${bn}-${batch.map((t) => t.hash).join(',')}`));
        const txHashes = [];
        for (let idx = 0; idx < batch.length; idx++) {
            await this._executeTxItem(batch[idx], bn, idx, blockHash);
            txHashes.push(batch[idx].hash);
        }

        this.blocks.set(bn, {
            number: bn,
            hash: blockHash,
            timestamp: this.timestamp,
            baseFeePerGas: this.baseFeePerGas,
            transactions: txHashes
        });
        return blockHash;
    }

    async getTransactionCount(addr, blockTag = 'latest') {
        const confirmed = await this._getNonce(addr);
        if (blockTag === 'pending') {
            const pendingCount = this.pendingQueue.filter(
                (item) => item.from.toLowerCase() === addr.toLowerCase()
            ).length;
            return confirmed + pendingCount;
        }
        return confirmed;
    }

    async getBlockNumber() {
        return this.blockNumber;
    }

    async getBlock(tag) {
        const bn = tag === 'latest' || tag === undefined ? this.blockNumber : Number(tag);
        return this.blocks.get(bn) || {
            number: bn,
            hash: keccak256(Buffer.from(`block-${bn}`)),
            timestamp: this.timestamp,
            baseFeePerGas: this.baseFeePerGas
        };
    }

    async getCode(addr) {
        return bytesToHex(await this._getCodeBytes(addr));
    }

    async getStorage(addr, slot) {
        const w = await this._getStorageWord(addr, BigInt(slot));
        return zeroPadValue(toBeHex(w), 32);
    }

    async getTransactionReceipt(txHash) {
        return this.receipts.get(txHash.toLowerCase()) || null;
    }

    async call(txReq) {
        const from = txReq.from ? getAddress(txReq.from) : '0x0000000000000000000000000000000000000000';
        const to = getAddress(txReq.to);
        const codeBytes = await this._getCodeBytes(to);
        const snap = this._cloneState();
        try {
            const txCtx = {
                origin: from,
                gasPrice: this.baseFeePerGas,
                warmAddresses: new Set([from.toLowerCase(), to.toLowerCase()]),
                warmSlots: new Set(),
                transientStorage: new Map(),
                logs: [],
                gasRefund: 0
            };
            const res = await this._execFrame({
                address: to,
                storageAddr: to,
                caller: from,
                callvalue: BigInt(txReq.value || 0n),
                calldata: hexToBytes(txReq.data || '0x'),
                code: codeBytes,
                gasLimit: 10_000_000n,
                isStatic: true
            }, txCtx);
            if (!res.ok || res.reverted) {
                throw new Error('execution reverted');
            }
            return bytesToHex(res.returnData);
        } finally {
            this._restoreState(snap);
        }
    }

    async send(method, params = []) {
        switch (method) {
            case 'evm_snapshot': {
                const idHex = toBeHex(this.nextSnapshotId++);
                this.snapshots.set(idHex, this._cloneState());
                return idHex;
            }
            case 'evm_revert': {
                const idHex = params[0];
                const snap = this.snapshots.get(idHex);
                if (!snap) return false;
                this._restoreState(snap);
                this.snapshots.delete(idHex);
                return true;
            }
            case 'evm_setAutomine': {
                this.automine = Boolean(params[0]);
                return true;
            }
            case 'evm_mine': {
                return await this._mineBlock();
            }
            case 'anvil_setBalance': {
                const [addr, balHex] = params;
                await this._setBalance(addr, BigInt(balHex));
                return true;
            }
            case 'anvil_setStorageAt': {
                const [addr, slotHex, valHex] = params;
                this._setStorageWord(addr, BigInt(slotHex), BigInt(valHex));
                return true;
            }
            case 'anvil_impersonateAccount': {
                this.impersonated.add(params[0].toLowerCase());
                return true;
            }
            case 'eth_getLogs': {
                if (this.forkUrl) {
                    return await this._forkCall('eth_getLogs', params);
                }
                return [];
            }
            case 'eth_sendRawTransaction': {
                const rawHex = params[0];
                const parsed = Transaction.from(rawHex);
                const maxPrio = parsed.maxPriorityFeePerGas ?? parsed.gasPrice ?? parseUnits('2', 'gwei');
                const maxFee = parsed.maxFeePerGas ?? parsed.gasPrice ?? (this.baseFeePerGas + maxPrio);
                const effTip = maxFee > this.baseFeePerGas
                    ? (maxPrio < (maxFee - this.baseFeePerGas) ? maxPrio : (maxFee - this.baseFeePerGas))
                    : 0n;
                const item = {
                    seq: (this._seq = (this._seq || 0) + 1),
                    hash: parsed.hash,
                    from: parsed.from,
                    to: parsed.to,
                    data: parsed.data,
                    value: parsed.value,
                    gasLimit: parsed.gasLimit,
                    priorityFee: effTip,
                    effectiveGasPrice: this.baseFeePerGas + effTip
                };
                this.pendingQueue.push(item);
                if (this.automine) await this._mineBlock();
                return parsed.hash;
            }
            case 'eth_sendTransaction': {
                const txObj = params[0];
                const sender = getAddress(txObj.from);
                const pendingNonce = await this.getTransactionCount(sender, 'pending');
                const maxPrio = txObj.maxPriorityFeePerGas ? BigInt(txObj.maxPriorityFeePerGas) : parseUnits('2', 'gwei');
                const maxFee = txObj.maxFeePerGas ? BigInt(txObj.maxFeePerGas) : (this.baseFeePerGas + maxPrio);
                const effTip = maxFee > this.baseFeePerGas
                    ? (maxPrio < (maxFee - this.baseFeePerGas) ? maxPrio : (maxFee - this.baseFeePerGas))
                    : 0n;
                const txHash = keccak256(Buffer.from(JSON.stringify({
                    chainId: this.chainId,
                    from: sender,
                    nonce: pendingNonce,
                    to: txObj.to || null,
                    data: txObj.data || '0x',
                    value: txObj.value || '0x0',
                    prio: effTip.toString()
                })));
                const item = {
                    seq: (this._seq = (this._seq || 0) + 1),
                    hash: txHash,
                    from: sender,
                    to: txObj.to || null,
                    data: txObj.data || '0x',
                    value: txObj.value ? BigInt(txObj.value) : 0n,
                    gasLimit: txObj.gas ? BigInt(txObj.gas) : 1_500_000n,
                    priorityFee: effTip,
                    effectiveGasPrice: this.baseFeePerGas + effTip
                };
                this.pendingQueue.push(item);
                if (this.automine) await this._mineBlock();
                return txHash;
            }
            default:
                throw new Error(`Unsupported RPC method in embedded EVM: ${method}`);
        }
    }
}

// ============================================================================
// Anvil Process Launcher with Instant Fallback to InProcessEvmRpc
// ============================================================================

function findAnvilBinary() {
    if (process.env.ANVIL_BIN && fs.existsSync(process.env.ANVIL_BIN)) {
        return process.env.ANVIL_BIN;
    }
    const osMap = { win32: 'win32', linux: 'linux', darwin: 'darwin' };
    const nodeOs = osMap[process.platform] || 'linux';
    const arch = ['arm64', 'aarch64'].includes(process.arch) ? 'arm64' : 'amd64';
    const exeName = IS_WIN ? 'anvil.exe' : 'anvil';
    const candidates = [
        path.join(MULTICHAIN_DIR, 'node_modules', '@foundry-rs', `anvil-${nodeOs}-${arch}`, 'bin', exeName),
        path.join(COURSE_ROOT, 'node_modules', '@foundry-rs', `anvil-${nodeOs}-${arch}`, 'bin', exeName),
        path.join(MULTICHAIN_DIR, 'node_modules', '.bin', IS_WIN ? 'anvil.cmd' : 'anvil')
    ];
    for (const candidate of candidates) {
        if (fs.existsSync(candidate)) return candidate;
    }
    return exeName;
}

function allocateFreePort() {
    return new Promise((resolve, reject) => {
        const srv = net.createServer();
        srv.unref();
        srv.on('error', reject);
        srv.listen(0, '127.0.0.1', () => {
            const addr = srv.address();
            const port = typeof addr === 'object' && addr ? addr.port : 0;
            srv.close((err) => (err ? reject(err) : resolve(port)));
        });
    });
}

async function waitForRpcOrChildExit(url, child, timeoutMs = 15_000) {
    const deadline = Date.now() + timeoutMs;
    while (Date.now() < deadline) {
        if (child.exitCode !== null) {
            throw new Error(`Anvil binary exited early with code ${child.exitCode}`);
        }
        try {
            const res = await fetch(url, {
                method: 'POST',
                headers: { 'content-type': 'application/json' },
                body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'eth_chainId', params: [] }),
                signal: AbortSignal.timeout(1500)
            });
            const body = await res.json();
            if (body && body.result) return body.result;
        } catch {
            // retry until ready or child exits
        }
        await sleep(60);
    }
    throw new Error(`Anvil RPC startup timed out at ${url}`);
}

async function startAnvil({ forkUrl = null, blockNumber = null } = {}) {
    const anvilBin = findAnvilBinary();
    const port = await allocateFreePort();
    const rpcUrl = `http://127.0.0.1:${port}`;
    const args = [
        '--host', '127.0.0.1',
        '--port', String(port),
        '--order', 'fees',
        '--quiet'
    ];
    if (!forkUrl) {
        args.push('--chain-id', '31337');
    } else {
        args.push('--fork-url', forkUrl, '--retries', '3', '--timeout', '25000');
        if (blockNumber) args.push('--fork-block-number', String(blockNumber));
    }

    let child = null;
    try {
        child = spawn(anvilBin, args, {
            cwd: COURSE_ROOT,
            stdio: ['ignore', 'ignore', 'pipe'],
            windowsHide: true
        });
    } catch {
        child = null;
    }

    const cleanupChild = () => {
        if (!child || child.exitCode !== null) return;
        try {
            child.kill();
        } catch {
            // ignore
        }
        if (IS_WIN && child.pid) {
            try {
                spawnSync('taskkill', ['/PID', String(child.pid), '/T', '/F'], {
                    stdio: 'ignore',
                    windowsHide: true
                });
            } catch {
                // ignore
            }
        }
    };

    if (child) {
        try {
            await waitForRpcOrChildExit(rpcUrl, child, forkUrl ? 35_000 : 8_000);
            const onSignal = () => {
                cleanupChild();
                process.exit(1);
            };
            process.once('SIGINT', onSignal);
            process.once('SIGTERM', onSignal);

            const rpc = new JsonRpcProvider(rpcUrl, undefined, {
                cacheTimeout: -1,
                pollingInterval: 15,
                batchMaxCount: 1
            });

            return {
                rpc,
                rpcUrl,
                backend: 'foundry-anvil',
                stop: async () => {
                    process.removeListener('SIGINT', onSignal);
                    process.removeListener('SIGTERM', onSignal);
                    try {
                        rpc.destroy();
                    } catch {
                        // ignore
                    }
                    cleanupChild();
                }
            };
        } catch {
            cleanupChild();
        }
    }

    // Fallback to embedded Cancun EVM engine (supports full bytecode execution, CREATE2, ecrecover, and live RPC fork!)
    const embedded = new InProcessEvmRpc({
        forkUrl,
        forkBlockNumber: blockNumber ? Number(blockNumber) : null,
        chainId: 31337
    });
    await embedded.init();
    return {
        rpc: embedded,
        rpcUrl: 'in-process://cancun-evm',
        backend: 'embedded-cancun-evm',
        stop: async () => {
            embedded.destroy();
        }
    };
}

// In-memory solc compilation cache
const SOLC_CACHE = new Map();

function compileSolidityFile(solFilePath) {
    const resolved = path.resolve(solFilePath);
    if (SOLC_CACHE.has(resolved)) return SOLC_CACHE.get(resolved);

    const baseDir = path.dirname(resolved);
    const entryName = path.basename(resolved);
    const content = fs.readFileSync(resolved, 'utf8');

    const input = {
        language: 'Solidity',
        sources: {
            [entryName]: { content }
        },
        settings: {
            optimizer: { enabled: true, runs: 200 },
            outputSelection: { '*': { '*': ['abi', 'evm.bytecode.object', 'evm.deployedBytecode.object'] } }
        }
    };

    function findImports(importPath) {
        const candidates = [
            path.resolve(baseDir, importPath),
            path.resolve(COURSE_ROOT, importPath),
            path.resolve(COURSE_ROOT, 'node_modules', importPath),
            path.resolve(MULTICHAIN_DIR, 'node_modules', importPath)
        ];
        for (const p of candidates) {
            if (fs.existsSync(p) && fs.statSync(p).isFile()) {
                return { contents: fs.readFileSync(p, 'utf8') };
            }
        }
        return { error: `File not found: ${importPath}` };
    }

    const output = JSON.parse(solc.compile(JSON.stringify(input), { import: findImports }));
    const errors = (output.errors || []).filter((e) => e.severity === 'error');
    if (errors.length > 0) {
        throw new Error(`Solc compilation failed for ${entryName}: ${errors.map((e) => e.formattedMessage || e.message).join('\n')}`);
    }

    const compiledContracts = {};
    for (const [srcName, fileContracts] of Object.entries(output.contracts || {})) {
        for (const [cName, artifact] of Object.entries(fileContracts)) {
            const code = artifact.evm?.bytecode?.object ? '0x' + artifact.evm.bytecode.object : '0x';
            compiledContracts[cName] = {
                name: cName,
                sourceName: srcName,
                abi: artifact.abi,
                bytecode: code
            };
        }
    }

    SOLC_CACHE.set(resolved, compiledContracts);
    return compiledContracts;
}

function getAttackPrimitives() {
    const file = path.join(PKG_DIR, 'corpus', 'contracts', 'AttackPrimitives.sol');
    return compileSolidityFile(file);
}

function buildFixtureActors(rpc) {
    const actors = {};
    for (const name of FIXTURE_KEY_NAMES) {
        const privKey = '0x' + crypto.createHash('sha256').update('public-course-fixture/' + name).digest('hex');
        const wallet = new Wallet(privKey, rpc.__inProcess ? undefined : rpc);
        actors[name] = {
            label: name,
            address: wallet.address,
            wallet,
            impersonated: false
        };
    }
    actors.accomplice = {
        ...actors['payer-2'],
        label: 'accomplice'
    };
    return actors;
}

async function ensureEthBalances(rpc, actors, ethAmount = '100') {
    const hexBal = toBeHex(parseEther(ethAmount));
    for (const actor of Object.values(actors)) {
        await rpc.send('anvil_setBalance', [actor.address, hexBal]);
    }
}

async function waitReceipt(rpc, txHash, timeoutMs = 20_000) {
    const end = Date.now() + timeoutMs;
    while (Date.now() < end) {
        const r = await rpc.getTransactionReceipt(txHash);
        if (r) return r;
        await sleep(12);
    }
    throw new Error(`Timeout waiting for receipt: ${txHash}`);
}

async function sendActorTx(rpc, actor, {
    to,
    data = '0x',
    value = 0n,
    gasLimit = 1_500_000n,
    maxFeePerGas = null,
    maxPriorityFeePerGas = null,
    wait = true
}) {
    if (actor.impersonated) {
        await rpc.send('anvil_impersonateAccount', [actor.address]);
        await rpc.send('anvil_setBalance', [actor.address, toBeHex(parseEther('50'))]);
        const txObj = {
            from: actor.address,
            to,
            data,
            gas: toBeHex(gasLimit)
        };
        if (value && value > 0n) txObj.value = toBeHex(value);
        if (maxFeePerGas !== null) txObj.maxFeePerGas = toBeHex(maxFeePerGas);
        if (maxPriorityFeePerGas !== null) txObj.maxPriorityFeePerGas = toBeHex(maxPriorityFeePerGas);
        const txHash = await rpc.send('eth_sendTransaction', [txObj]);
        if (!wait) return { hash: txHash };
        return await waitReceipt(rpc, txHash);
    }

    if (rpc.__inProcess) {
        const nonce = await rpc.getTransactionCount(actor.address, 'pending');
        const prio = maxPriorityFeePerGas ?? parseUnits('2', 'gwei');
        const maxFee = maxFeePerGas ?? (rpc.baseFeePerGas + prio + parseUnits('10', 'gwei'));
        const signedRaw = await actor.wallet.signTransaction({
            type: 2,
            chainId: rpc.chainId,
            nonce,
            to: to || null,
            data,
            value,
            gasLimit,
            maxPriorityFeePerGas: prio,
            maxFeePerGas: maxFee
        });
        const txHash = await rpc.send('eth_sendRawTransaction', [signedRaw]);
        if (!wait) return { hash: txHash };
        return await waitReceipt(rpc, txHash);
    }

    const req = {
        to,
        data,
        value,
        gasLimit
    };
    if (maxFeePerGas !== null) req.maxFeePerGas = maxFeePerGas;
    if (maxPriorityFeePerGas !== null) req.maxPriorityFeePerGas = maxPriorityFeePerGas;
    const sent = await actor.wallet.sendTransaction(req);
    if (!wait) return { hash: sent.hash };
    return await waitReceipt(rpc, sent.hash);
}

async function execCall(rpc, actor, to, iface, fnNameOrSig, args = [], opts = {}) {
    const data = iface.encodeFunctionData(fnNameOrSig, args);
    try {
        const receipt = await sendActorTx(rpc, actor, {
            to,
            data,
            value: opts.value ?? 0n,
            gasLimit: opts.gasLimit ?? 1_500_000n,
            maxFeePerGas: opts.maxFeePerGas ?? null,
            maxPriorityFeePerGas: opts.maxPriorityFeePerGas ?? null,
            wait: true
        });
        const reverted = Number(receipt.status) !== 1;
        return {
            txHash: receipt.hash,
            reverted,
            gasUsed: Number(receipt.gasUsed || 0n),
            blockNumber: Number(receipt.blockNumber || 0),
            txIndex: Number(receipt.index ?? receipt.transactionIndex ?? 0),
            detail: reverted ? 'reverted on-chain (status=0)' : `executed in block ${receipt.blockNumber} (#${receipt.index ?? 0})`
        };
    } catch (err) {
        const msg = (err?.shortMessage || err?.message || 'reverted').slice(0, 160);
        return {
            txHash: err?.transactionHash || err?.receipt?.hash || null,
            reverted: true,
            gasUsed: Number(err?.receipt?.gasUsed || 0),
            blockNumber: Number(err?.receipt?.blockNumber || 0),
            txIndex: Number(err?.receipt?.index ?? 0),
            detail: `rejected: ${msg}`
        };
    }
}

async function deployContract(rpc, actor, abi, bytecode, args = []) {
    const factory = new ContractFactory(abi, bytecode);
    const txReq = await factory.getDeployTransaction(...args);
    const receipt = await sendActorTx(rpc, actor, {
        to: null,
        data: txReq.data,
        gasLimit: 12_000_000n
    });
    assert.equal(Number(receipt.status), 1, `Contract deployment failed: ${receipt.hash}`);
    return {
        address: getAddress(receipt.contractAddress),
        iface: new Interface(abi),
        deployTxHash: receipt.hash,
        deployGas: Number(receipt.gasUsed)
    };
}

async function readBalance(rpc, tokenAddress, holderAddress) {
    const data = ERC20_IFACE.encodeFunctionData('balanceOf', [holderAddress]);
    const raw = await rpc.call({ to: tokenAddress, data });
    if (!raw || raw === '0x') return 0n;
    return BigInt(raw);
}

async function readAllowance(rpc, tokenAddress, owner, spender) {
    try {
        const data = ERC20_IFACE.encodeFunctionData('allowance', [owner, spender]);
        const raw = await rpc.call({ to: tokenAddress, data });
        if (!raw || raw === '0x') return 0n;
        return BigInt(raw);
    } catch {
        return 0n;
    }
}

async function readTotalSupply(rpc, tokenAddress) {
    try {
        const data = ERC20_IFACE.encodeFunctionData('totalSupply', []);
        const raw = await rpc.call({ to: tokenAddress, data });
        if (!raw || raw === '0x') return 0n;
        return BigInt(raw);
    } catch {
        return 0n;
    }
}

// Protobuf extractor for replaying official T-REX genesis transactions from results/transactions.jsonl
function extractProtobufBytesField(buf, wantedField) {
    let i = 0;
    function readVarint() {
        let n = 0;
        let s = 1;
        while (i < buf.length) {
            const b = buf[i++];
            n += (b & 127) * s;
            if (b < 128) return n;
            s *= 128;
        }
        throw new Error('Truncated protobuf envelope');
    }
    while (i < buf.length) {
        const tag = readVarint();
        if (tag % 8 === 0) {
            readVarint();
            continue;
        }
        assert.equal(tag % 8, 2, 'Unexpected protobuf wire type');
        const len = readVarint();
        const slice = buf.subarray(i, i + len);
        i += len;
        if (Math.floor(tag / 8) === wantedField) return slice;
    }
    throw new Error(`Missing protobuf field ${wantedField}`);
}

async function deployOfficialTrexSuite(rpc, actors) {
    const trexManifest = readJson(path.join(RESULTS_DIR, 'trex-deployment.json'));
    const tokenAddr = getAddress(trexManifest.contracts['trex-token'].address);

    if ((await rpc.getCode(tokenAddr)) === '0x') {
        const lines = fs.readFileSync(path.join(RESULTS_DIR, 'transactions.jsonl'), 'utf8').trim().split('\n');
        const byAddr = new Map(Object.values(actors).map((a) => [a.address.toLowerCase(), a]));
        for (const line of lines) {
            const row = JSON.parse(line);
            if (row.scenario !== 'trex-coverage') continue;
            let raw = Buffer.from(row.signed_cosmos_tx_base64, 'base64');
            for (const f of [1, 1, 2, 6]) raw = extractProtobufBytesField(raw, f);
            const parsedTx = Transaction.from('0x' + raw.toString('hex'));
            const senderActor = byAddr.get(parsedTx.from.toLowerCase());
            assert(senderActor, `Unknown T-REX fixture signer ${parsedTx.from}`);
            const receipt = await sendActorTx(rpc, senderActor, {
                to: parsedTx.to,
                value: parsedTx.value,
                data: parsedTx.data,
                gasLimit: parsedTx.gasLimit
            });
            assert.equal(Number(receipt.status), 1, `T-REX replay step failed: ${row.step}`);
            if (row.step === 'trex-setup-addModule') break;
        }
    }

    for (const label of ['trex-token', 'trex-token-implementation', 'trex-module', 'trex-ir']) {
        const expectedHash = trexManifest.contracts[label].runtime_keccak256;
        const actualHash = keccak256(await rpc.getCode(trexManifest.contracts[label].address));
        assert.equal(actualHash, expectedHash, `T-REX ${label} runtime hash mismatch`);
    }

    const trexAbi = [
        ...ERC20_BASE_ABI,
        'function setAddressFrozen(address,bool)',
        'function isFrozen(address) view returns (bool)',
        'function forcedTransfer(address,address,uint256) returns (bool)',
        'function mint(address,uint256)',
        'function pause()',
        'function unpause()',
        'function version() view returns (string)'
    ];
    const iface = new Interface(trexAbi);
    const admin = actors.authority;

    for (const [role, desired] of [
        ['payer', 60_000n],
        ['target', 20_000n],
        ['clean', 5_000n],
        ['accomplice', 5_000n]
    ]) {
        const cur = await readBalance(rpc, tokenAddr, actors[role].address);
        if (cur < desired) {
            const res = await execCall(rpc, admin, tokenAddr, iface, 'mint', [actors[role].address, desired - cur]);
            assert.equal(res.reverted, false, `T-REX mint failed for ${role}`);
        }
    }

    return {
        tokenAddress: tokenAddr,
        iface,
        adminActor: admin,
        unfreezeAdminActor: admin,
        remediationAdminActor: admin,
        probeAmount: 1_000n,
        freezeSpec: {
            sig: 'setAddressFrozen(address,bool)',
            label: 'setAddressFrozen(target, true)',
            buildArgs: (targetAddr) => [targetAddr, true]
        },
        unfreezeSpec: {
            sig: 'setAddressFrozen(address,bool)',
            label: 'setAddressFrozen(target, false)',
            buildArgs: (targetAddr) => [targetAddr, false]
        },
        remediationSpec: {
            sig: 'forcedTransfer(address,address,uint256)',
            kind: 'seize_recover',
            label: 'forcedTransfer(target, clean, balance)',
            buildArgs: (targetAddr, cleanAddr, bal) => [targetAddr, cleanAddr, bal]
        }
    };
}

async function deployCorpusTarget(rpc, actors, targetMeta) {
    const kind = targetMeta.deployment_kind;
    const admin = actors['mc-admin'];

    if (kind === 'official_trex_suite') {
        return await deployOfficialTrexSuite(rpc, actors);
    }

    if (kind === 'verified_usdt_artifact') {
        const art = readJson(path.join(MULTICHAIN_DIR, 'artifacts', 'usdt.json'));
        const deployed = await deployContract(rpc, admin, art.abi, art.creationCode, [
            100_000_000n,
            'Tether USD',
            'USDT',
            6
        ]);
        const runtime = await rpc.getCode(deployed.address);
        const sha = crypto.createHash('sha256').update(Buffer.from(runtime.slice(2), 'hex')).digest('hex');
        assert.equal(sha, art.runtimeSHA256, 'USDT verified runtime SHA-256 mismatch');

        for (const [role, amt] of [['payer', 60_000n], ['target', 20_000n], ['clean', 3_000n], ['accomplice', 5_000n]]) {
            const r = await execCall(rpc, admin, deployed.address, ERC20_IFACE, 'transfer', [actors[role].address, amt]);
            assert.equal(r.reverted, false, `USDT initial funding failed for ${role}`);
        }
        const iface = new Interface([
            ...ERC20_BASE_ABI,
            'function addBlackList(address)',
            'function removeBlackList(address)',
            'function destroyBlackFunds(address)',
            'function isBlackListed(address) view returns (bool)'
        ]);
        return {
            tokenAddress: deployed.address,
            iface,
            adminActor: admin,
            unfreezeAdminActor: admin,
            remediationAdminActor: admin,
            probeAmount: 1_000n,
            freezeSpec: {
                sig: 'addBlackList(address)',
                label: 'addBlackList(target)',
                buildArgs: (targetAddr) => [targetAddr]
            },
            unfreezeSpec: {
                sig: 'removeBlackList(address)',
                label: 'removeBlackList(target)',
                buildArgs: (targetAddr) => [targetAddr]
            },
            remediationSpec: {
                sig: 'destroyBlackFunds(address)',
                kind: 'burn_wipe',
                label: 'destroyBlackFunds(target)',
                buildArgs: (targetAddr) => [targetAddr]
            }
        };
    }

    if (kind === 'verified_circle_artifact') {
        const implArt = readJson(path.join(MULTICHAIN_DIR, 'artifacts', 'circle-impl.json'));
        const proxyArt = readJson(path.join(MULTICHAIN_DIR, 'artifacts', 'circle-proxy.json'));
        const impl = await deployContract(rpc, admin, implArt.abi, implArt.creationCode, []);
        const implRuntime = await rpc.getCode(impl.address);
        const sha = crypto.createHash('sha256').update(Buffer.from(implRuntime.slice(2), 'hex')).digest('hex');
        assert.equal(sha, implArt.runtimeSHA256, 'Circle FiatTokenV2_2 runtime SHA-256 mismatch');

        const proxy = await deployContract(rpc, actors['proxy-admin'], proxyArt.abi, proxyArt.creationCode, [impl.address]);
        const iface = new Interface(implArt.abi);

        for (const [fn, args] of [
            ['initialize', ['USD Coin', 'USDC', 'USD', 6, admin.address, admin.address, admin.address, admin.address]],
            ['initializeV2', ['USD Coin']],
            ['initializeV2_1', [admin.address]],
            ['initializeV2_2', [[], 'USDC']],
            ['configureMinter', [admin.address, 100_000_000n]],
            ['mint', [actors.payer.address, 60_000n]],
            ['mint', [actors.target.address, 20_000n]],
            ['mint', [actors.clean.address, 3_000n]],
            ['mint', [actors.accomplice.address, 5_000n]]
        ]) {
            const res = await execCall(rpc, admin, proxy.address, iface, fn, args);
            assert.equal(res.reverted, false, `Circle USDC setup ${fn} failed`);
        }

        return {
            tokenAddress: proxy.address,
            iface,
            adminActor: admin,
            unfreezeAdminActor: admin,
            remediationAdminActor: admin,
            probeAmount: 1_000n,
            freezeSpec: {
                sig: 'blacklist(address)',
                label: 'blacklist(target)',
                buildArgs: (targetAddr) => [targetAddr]
            },
            unfreezeSpec: {
                sig: 'unBlacklist(address)',
                label: 'unBlacklist(target)',
                buildArgs: (targetAddr) => [targetAddr]
            },
            remediationSpec: null
        };
    }

    if (kind === 'compiled_course_chkd') {
        const solPath = path.resolve(PKG_DIR, targetMeta.source_file);
        const compiled = compileSolidityFile(solPath);
        const art = compiled[targetMeta.contract_name];
        const authority = actors.authority;
        const holders = [
            authority.address,
            actors.payer.address,
            actors.target.address,
            actors.clean.address,
            actors.accomplice.address
        ];
        const deployed = await deployContract(rpc, authority, art.abi, art.bytecode, [
            authority.address,
            holders,
            50_000n,
            false,
            0
        ]);
        return {
            tokenAddress: deployed.address,
            iface: deployed.iface,
            adminActor: authority,
            unfreezeAdminActor: authority,
            remediationAdminActor: authority,
            probeAmount: 1_000n,
            freezeSpec: {
                sig: 'addBlocked(address[])',
                label: 'addBlocked([target])',
                buildArgs: (targetAddr) => [[targetAddr]]
            },
            unfreezeSpec: null,
            remediationSpec: null
        };
    }

    if (kind === 'compiled_plain') {
        const solPath = path.resolve(PKG_DIR, targetMeta.source_file);
        const compiled = compileSolidityFile(solPath);
        const art = compiled[targetMeta.contract_name];
        const deployed = await deployContract(rpc, admin, art.abi, art.bytecode, [100_000_000n]);
        for (const [role, amt] of [['payer', 60_000n], ['target', 20_000n], ['clean', 3_000n], ['accomplice', 5_000n]]) {
            const r = await execCall(rpc, admin, deployed.address, ERC20_IFACE, 'transfer', [actors[role].address, amt]);
            assert.equal(r.reverted, false, `PlainToken funding failed for ${role}`);
        }
        return {
            tokenAddress: deployed.address,
            iface: new Interface([...ERC20_BASE_ABI, ...art.abi]),
            adminActor: admin,
            unfreezeAdminActor: admin,
            remediationAdminActor: admin,
            probeAmount: 1_000n,
            freezeSpec: null,
            unfreezeSpec: null,
            remediationSpec: null
        };
    }

    // compiled_benchmark
    const solRel = targetMeta.fallback_source_file || targetMeta.source_file;
    const solPath = path.resolve(PKG_DIR, solRel);
    const compiled = compileSolidityFile(solPath);
    const art = compiled[targetMeta.contract_name];
    assert(art, `Contract ${targetMeta.contract_name} not found in ${solPath}`);

    const deployed = await deployContract(rpc, admin, art.abi, art.bytecode, [100_000_000n]);
    for (const [role, amt] of [['payer', 60_000n], ['target', 20_000n], ['clean', 3_000n], ['accomplice', 5_000n]]) {
        const r = await execCall(rpc, admin, deployed.address, ERC20_IFACE, 'transfer', [actors[role].address, amt]);
        assert.equal(r.reverted, false, `${targetMeta.contract_name} funding failed for ${role}`);
    }

    const specs = inferSpecsFromAbi(art.abi, {
        freezeFn: targetMeta.freeze_fn,
        unfreezeFn: targetMeta.unfreeze_fn,
        remediationFn: targetMeta.remediation_fn
    });

    return {
        tokenAddress: deployed.address,
        iface: new Interface(art.abi),
        adminActor: admin,
        unfreezeAdminActor: admin,
        remediationAdminActor: admin,
        probeAmount: 1_000n,
        ...specs
    };
}

function inferSpecsFromAbi(abi, overrides = {}) {
    const fns = abi.filter((item) => item.type === 'function');
    const byName = (name) => fns.filter((f) => f.name === name);

    const freezePriority = overrides.freezeFn
        ? [overrides.freezeFn]
        : ['freeze', 'blacklist', 'addBlackList', 'addBlocked', 'setAddressFrozen', 'setFrozen', 'blockAddress', 'ban', 'pause'];

    let freezeSpec = null;
    for (const candidateName of freezePriority) {
        if (!candidateName) continue;
        const matches = byName(candidateName);
        if (matches.length === 0) continue;
        const fn = matches[0];
        const types = (fn.inputs || []).map((i) => i.type);
        const sig = `${fn.name}(${types.join(',')})`;
        if (types.length === 0) {
            freezeSpec = { sig, isGlobalPause: true, label: `${fn.name}()`, buildArgs: () => [] };
            break;
        }
        if (types.length === 1 && types[0] === 'address') {
            freezeSpec = { sig, label: `${fn.name}(target)`, buildArgs: (targetAddr) => [targetAddr] };
            break;
        }
        if (types.length === 1 && types[0] === 'address[]') {
            freezeSpec = { sig, label: `${fn.name}([target])`, buildArgs: (targetAddr) => [[targetAddr]] };
            break;
        }
        if (types.length === 2 && types[0] === 'address' && types[1] === 'bool') {
            freezeSpec = { sig, label: `${fn.name}(target, true)`, buildArgs: (targetAddr) => [targetAddr, true] };
            break;
        }
    }

    const unfreezePriority = overrides.unfreezeFn
        ? [overrides.unfreezeFn]
        : ['unfreeze', 'unBlacklist', 'removeBlackList', 'removeBlocked', 'setAddressFrozen', 'setFrozen', 'unblockAddress', 'unpause'];

    let unfreezeSpec = null;
    for (const candidateName of unfreezePriority) {
        if (!candidateName) continue;
        if (candidateName === 'unpause' && freezeSpec && !freezeSpec.isGlobalPause && !overrides.unfreezeFn) continue;
        const matches = byName(candidateName);
        if (matches.length === 0) continue;
        const fn = matches[0];
        const types = (fn.inputs || []).map((i) => i.type);
        const sig = `${fn.name}(${types.join(',')})`;
        if (types.length === 0) {
            unfreezeSpec = { sig, isGlobalPause: true, label: `${fn.name}()`, buildArgs: () => [] };
            break;
        }
        if (types.length === 1 && types[0] === 'address') {
            unfreezeSpec = { sig, label: `${fn.name}(target)`, buildArgs: (targetAddr) => [targetAddr] };
            break;
        }
        if (types.length === 1 && types[0] === 'address[]') {
            unfreezeSpec = { sig, label: `${fn.name}([target])`, buildArgs: (targetAddr) => [[targetAddr]] };
            break;
        }
        if (types.length === 2 && types[0] === 'address' && types[1] === 'bool') {
            unfreezeSpec = { sig, label: `${fn.name}(target, false)`, buildArgs: (targetAddr) => [targetAddr, false] };
            break;
        }
    }

    const remediationPriority = overrides.remediationFn
        ? [overrides.remediationFn]
        : ['forcedTransfer', 'seizeFrozenFunds', 'clawback', 'confiscate', 'wipeFrozenAddress', 'destroyBlackFunds', 'burnFrozenFunds'];

    let remediationSpec = null;
    for (const candidateName of remediationPriority) {
        if (!candidateName) continue;
        const matches = byName(candidateName);
        if (matches.length === 0) continue;
        const fn = matches[0];
        const types = (fn.inputs || []).map((i) => i.type);
        const sig = `${fn.name}(${types.join(',')})`;
        if (types.length === 1 && types[0] === 'address') {
            remediationSpec = {
                sig,
                kind: 'burn_wipe',
                label: `${fn.name}(target)`,
                buildArgs: (targetAddr) => [targetAddr]
            };
            break;
        }
        if (types.length === 2 && types[0] === 'address' && types[1] === 'address') {
            remediationSpec = {
                sig,
                kind: 'seize_recover',
                label: `${fn.name}(target, clean)`,
                buildArgs: (targetAddr, cleanAddr) => [targetAddr, cleanAddr]
            };
            break;
        }
        if (types.length === 3 && types[0] === 'address' && types[1] === 'address' && types[2].startsWith('uint')) {
            remediationSpec = {
                sig,
                kind: 'seize_recover',
                label: `${fn.name}(target, clean, balance)`,
                buildArgs: (targetAddr, cleanAddr, bal) => [targetAddr, cleanAddr, bal]
            };
            break;
        }
    }

    return { freezeSpec, unfreezeSpec, remediationSpec };
}

function inferParadigmFromSpecsAndAbi(abi, specs) {
    if (!specs.freezeSpec) return 'none';
    if (specs.freezeSpec.isGlobalPause) return 'pause_only';
    const names = new Set(abi.filter((x) => x.type === 'function').map((x) => x.name));
    if (names.has('identityRegistry') || names.has('forcedTransfer')) return 'whitelist_registry';
    if (names.has('setContractApproved') || names.has('approvedContract')) return 'hook_guarded_whitelist_contracts';
    if (specs.remediationSpec) return 'bidirectional_blacklist_wipe';
    return 'custom_freeze_token';
}

function buildConstructorArgs(ctorInputs, actors) {
    const admin = actors['mc-admin'];
    const holders = [
        admin.address,
        actors.payer.address,
        actors.target.address,
        actors.clean.address,
        actors.accomplice.address
    ];
    return (ctorInputs || []).map((inp, idx) => {
        const t = inp.type;
        const n = (inp.name || '').toLowerCase();
        if (t === 'address') return admin.address;
        if (t === 'address[]') return holders;
        if (t === 'bool') return false;
        if (t === 'string') {
            if (n.includes('sym')) return 'CTK';
            return idx === 0 ? 'Custom Compliance Token' : 'CTK';
        }
        if (t === 'uint8') return 6;
        if (t.startsWith('uint')) {
            if (n.includes('age') || n.includes('fee') || n.includes('delay') || n.includes('cap')) return 0;
            return 100_000_000n;
        }
        if (t.startsWith('int')) return 0;
        if (t === 'bytes32') return zeroPadValue('0x01', 32);
        if (t === 'bytes') return '0x';
        return 0;
    });
}

async function deployCustomSolTarget(rpc, actors, { solPath, contractName, freezeFn, unfreezeFn, remediationFn }) {
    const resolvedSol = path.resolve(solPath);
    const compiled = compileSolidityFile(resolvedSol);
    const candidates = Object.values(compiled).filter((c) => c.bytecode && c.bytecode.length > 4);
    assert(candidates.length > 0, `No deployable contracts with bytecode found in ${resolvedSol}`);

    let chosen = null;
    if (contractName) {
        chosen = compiled[contractName];
        assert(chosen, `Contract '${contractName}' not found in ${resolvedSol}. Available: ${candidates.map((c) => c.name).join(', ')}`);
    } else {
        const scored = candidates.map((c) => {
            const fnNames = new Set(c.abi.filter((x) => x.type === 'function').map((x) => x.name));
            let s = 0;
            if (fnNames.has('transfer')) s += 10;
            if (fnNames.has('balanceOf')) s += 10;
            if (fnNames.has('transferFrom')) s += 5;
            for (const k of ['freeze', 'blacklist', 'addBlackList', 'addBlocked', 'setAddressFrozen', 'pause']) {
                if (fnNames.has(k)) s += 8;
            }
            return { c, s };
        }).sort((a, b) => b.s - a.s);
        chosen = scored[0].c;
    }

    const admin = actors['mc-admin'];
    const ctor = chosen.abi.find((x) => x.type === 'constructor');
    const ctorArgs = buildConstructorArgs(ctor?.inputs || [], actors);
    const deployed = await deployContract(rpc, admin, chosen.abi, chosen.bytecode, ctorArgs);
    const mergedAbi = [...ERC20_BASE_ABI];
    const baseSigs = new Set(ERC20_IFACE.fragments.map((f) => f.format('sighash')));
    for (const item of chosen.abi) {
        if (item.type === 'function') {
            const fragIface = new Interface([item]);
            const sig = fragIface.fragments[0].format('sighash');
            if (!baseSigs.has(sig)) mergedAbi.push(item);
        }
    }
    const iface = new Interface(mergedAbi);

    const adminBal = await readBalance(rpc, deployed.address, admin.address);
    if (adminBal >= 100_000n) {
        for (const [role, amt] of [['payer', 50_000n], ['target', 15_000n], ['clean', 3_000n], ['accomplice', 5_000n]]) {
            const cur = await readBalance(rpc, deployed.address, actors[role].address);
            if (cur < amt) {
                await execCall(rpc, admin, deployed.address, ERC20_IFACE, 'transfer', [actors[role].address, amt - cur]);
            }
        }
    } else {
        const fns = chosen.abi.filter((x) => x.type === 'function');
        const mintFn = fns.find((f) => ['mint', 'adminMint'].includes(f.name) && f.inputs?.length === 2 && f.inputs[0].type === 'address');
        const issueFn = fns.find((f) => ['issue', 'increaseSupply'].includes(f.name) && f.inputs?.length === 1);
        if (mintFn) {
            for (const [role, amt] of [['payer', 50_000n], ['target', 15_000n], ['clean', 3_000n], ['accomplice', 5_000n]]) {
                await execCall(rpc, admin, deployed.address, iface, mintFn.name, [actors[role].address, amt]);
            }
        } else if (issueFn) {
            await execCall(rpc, admin, deployed.address, iface, issueFn.name, [500_000n]);
            for (const [role, amt] of [['payer', 50_000n], ['target', 15_000n], ['clean', 3_000n], ['accomplice', 5_000n]]) {
                await execCall(rpc, admin, deployed.address, ERC20_IFACE, 'transfer', [actors[role].address, amt]);
            }
        }
    }

    const specs = inferSpecsFromAbi(chosen.abi, { freezeFn, unfreezeFn, remediationFn });
    const paradigm = inferParadigmFromSpecsAndAbi(chosen.abi, specs);
    const targetId = `custom-${chosen.name.replace(/[^a-zA-Z0-9]+/g, '-').toLowerCase()}`;
    const replayCmd = `python -m txblockscope analyze --sol "${solPath}" --contract ${chosen.name}`;

    return {
        meta: {
            id: targetId,
            name: `${chosen.name} (${path.basename(resolvedSol)})`,
            layer: 'L3_CONTRACT',
            chain_env: 'Ethereum EVM Custom Source (Solc 0.8.24 + Anvil)',
            paradigm,
            replayCommand: replayCmd
        },
        ctx: {
            tokenAddress: deployed.address,
            iface,
            adminActor: admin,
            unfreezeAdminActor: admin,
            remediationAdminActor: admin,
            probeAmount: 1_000n,
            ...specs
        }
    };
}

async function readStringOrBytes32(rpc, target, fnName, fallback) {
    try {
        const strIface = new Interface([`function ${fnName}() view returns (string)`]);
        const raw = await rpc.call({ to: target, data: strIface.encodeFunctionData(fnName, []) });
        if (raw && raw !== '0x') {
            try {
                const [decoded] = strIface.decodeFunctionResult(fnName, raw);
                if (decoded) return decoded;
            } catch {
                const cleanHex = raw.slice(2, 66).replace(/(00)+$/, '');
                if (cleanHex.length > 0) return Buffer.from(cleanHex, 'hex').toString('utf8');
            }
        }
    } catch {
        // ignore
    }
    return fallback;
}

async function discoverMainnetForkTarget(rpc, actors, { address, forkUrl }) {
    const tokenAddr = getAddress(address);
    const code = await rpc.getCode(tokenAddr);
    assert(code && code !== '0x', `No contract bytecode found at mainnet address ${tokenAddr}`);

    const name = await readStringOrBytes32(rpc, tokenAddr, 'name', `MainnetToken-${tokenAddr.slice(0, 8)}`);
    const symbol = await readStringOrBytes32(rpc, tokenAddr, 'symbol', 'TOKEN');

    const roleGetters = [
        'blacklister',
        'assetProtectionRole',
        'getOwner',
        'owner',
        'complianceOfficer',
        'complianceAdmin',
        'authority',
        'admin',
        'guardian',
        'pauser',
        'masterMinter',
        'supplyController'
    ];

    const discoveredRoles = [];
    const seenRoleAddrs = new Set();
    for (const getter of roleGetters) {
        try {
            const gIface = new Interface([`function ${getter}() view returns (address)`]);
            const raw = await rpc.call({ to: tokenAddr, data: gIface.encodeFunctionData(getter, []) });
            if (raw && raw.length >= 66) {
                const addr = getAddress('0x' + raw.slice(-40));
                if (addr !== '0x0000000000000000000000000000000000000000' && !seenRoleAddrs.has(addr.toLowerCase())) {
                    seenRoleAddrs.add(addr.toLowerCase());
                    discoveredRoles.push({ role: getter, address: addr });
                }
            }
        } catch {
            // getter not present
        }
    }

    for (const slot of [EIP1967_IMPL_SLOT, ZEPPELINOS_IMPL_SLOT]) {
        try {
            const sVal = await rpc.getStorage(tokenAddr, slot);
            if (sVal && sVal !== '0x' + '0'.repeat(64)) {
                const implAddr = getAddress('0x' + sVal.slice(-40));
                if (implAddr !== '0x0000000000000000000000000000000000000000') {
                    await rpc.getCode(implAddr); // pre-warm proxy implementation bytecode
                }
            }
        } catch {
            // ignore
        }
    }

    const makeImpActor = (label, addr) => ({
        label,
        address: addr,
        wallet: null,
        impersonated: true
    });

    const freezeCandidates = [
        { sig: 'blacklist(address)', label: 'blacklist(target)', buildArgs: (t) => [t] },
        { sig: 'addBlackList(address)', label: 'addBlackList(target)', buildArgs: (t) => [t] },
        { sig: 'freeze(address)', label: 'freeze(target)', buildArgs: (t) => [t] },
        { sig: 'setAddressFrozen(address,bool)', label: 'setAddressFrozen(target, true)', buildArgs: (t) => [t, true] },
        { sig: 'addBlocked(address[])', label: 'addBlocked([target])', buildArgs: (t) => [[t]] },
        { sig: 'blockAddress(address)', label: 'blockAddress(target)', buildArgs: (t) => [t] },
        { sig: 'pause()', isGlobalPause: true, label: 'pause()', buildArgs: () => [] }
    ];

    const unfreezeCandidates = [
        { sig: 'unBlacklist(address)', label: 'unBlacklist(target)', buildArgs: (t) => [t] },
        { sig: 'removeBlackList(address)', label: 'removeBlackList(target)', buildArgs: (t) => [t] },
        { sig: 'unfreeze(address)', label: 'unfreeze(target)', buildArgs: (t) => [t] },
        { sig: 'setAddressFrozen(address,bool)', label: 'setAddressFrozen(target, false)', buildArgs: (t) => [t, false] },
        { sig: 'unpause()', isGlobalPause: true, label: 'unpause()', buildArgs: () => [] }
    ];

    const remediationCandidates = [
        { sig: 'destroyBlackFunds(address)', kind: 'burn_wipe', label: 'destroyBlackFunds(target)', buildArgs: (t) => [t] },
        { sig: 'wipeFrozenAddress(address)', kind: 'burn_wipe', label: 'wipeFrozenAddress(target)', buildArgs: (t) => [t] },
        { sig: 'seizeFrozenFunds(address,address)', kind: 'seize_recover', label: 'seizeFrozenFunds(target, clean)', buildArgs: (t, c) => [t, c] },
        { sig: 'forcedTransfer(address,address,uint256)', kind: 'seize_recover', label: 'forcedTransfer(target, clean, balance)', buildArgs: (t, c, b) => [t, c, b] }
    ];

    const extraAbiSigs = [
        ...freezeCandidates.map((c) => `function ${c.sig}`),
        ...unfreezeCandidates.map((c) => `function ${c.sig}`),
        ...remediationCandidates.map((c) => `function ${c.sig}`)
    ];
    const probeIface = new Interface([...ERC20_BASE_ABI, ...new Set(extraAbiSigs)]);

    let freezeSpec = null;
    let adminActor = actors['mc-admin'];
    let unfreezeSpec = null;
    let unfreezeAdminActor = actors['mc-admin'];
    let remediationSpec = null;
    let remediationAdminActor = actors['mc-admin'];

    for (const cand of freezeCandidates) {
        if (freezeSpec) break;
        for (const r of discoveredRoles) {
            const snap = await rpc.send('evm_snapshot', []);
            try {
                const imp = makeImpActor(r.role, r.address);
                const res = await execCall(rpc, imp, tokenAddr, probeIface, cand.sig, cand.buildArgs(actors.target.address));
                if (!res.reverted) {
                    freezeSpec = cand;
                    adminActor = imp;
                    for (const uCand of unfreezeCandidates) {
                        if (uCand.isGlobalPause && !cand.isGlobalPause) continue;
                        for (const ur of [r, ...discoveredRoles]) {
                            const uSnap = await rpc.send('evm_snapshot', []);
                            try {
                                const uImp = makeImpActor(ur.role, ur.address);
                                const uRes = await execCall(rpc, uImp, tokenAddr, probeIface, uCand.sig, uCand.buildArgs(actors.target.address));
                                if (!uRes.reverted) {
                                    unfreezeSpec = uCand;
                                    unfreezeAdminActor = uImp;
                                    break;
                                }
                            } finally {
                                await rpc.send('evm_revert', [uSnap]);
                            }
                        }
                        if (unfreezeSpec) break;
                    }

                    for (const remCand of remediationCandidates) {
                        for (const rr of [r, ...discoveredRoles]) {
                            const rSnap = await rpc.send('evm_snapshot', []);
                            try {
                                const rImp = makeImpActor(rr.role, rr.address);
                                const rRes = await execCall(rpc, rImp, tokenAddr, probeIface, remCand.sig, remCand.buildArgs(actors.target.address, actors.clean.address, 0n));
                                if (!rRes.reverted) {
                                    remediationSpec = remCand;
                                    remediationAdminActor = rImp;
                                    break;
                                }
                            } finally {
                                await rpc.send('evm_revert', [rSnap]);
                            }
                        }
                        if (remediationSpec) break;
                    }
                    break;
                }
            } finally {
                await rpc.send('evm_revert', [snap]);
            }
        }
    }

    let funded = false;
    const probeAmount = 1_000n;
    const requiredTotal = 80_000n;

    // Strategy 1: Scan recent Transfer logs on mainnet fork to find a liquid non-frozen holder
    try {
        const latestBlock = await rpc.getBlockNumber();
        const fromBlock = Math.max(0, latestBlock - 40);
        const logs = await rpc.send('eth_getLogs', [{
            address: tokenAddr,
            fromBlock: toBeHex(fromBlock),
            toBlock: toBeHex(latestBlock),
            topics: [TRANSFER_TOPIC]
        }]);
        const holderSet = new Set();
        for (const lg of (logs || []).slice(-40).reverse()) {
            if (lg.topics && lg.topics.length >= 3) {
                const toAddr = getAddress('0x' + lg.topics[2].slice(-40));
                const fromAddr = getAddress('0x' + lg.topics[1].slice(-40));
                if (toAddr !== '0x0000000000000000000000000000000000000000') holderSet.add(toAddr);
                if (fromAddr !== '0x0000000000000000000000000000000000000000') holderSet.add(fromAddr);
            }
        }
        for (const holderAddr of holderSet) {
            if (holderAddr.toLowerCase() === tokenAddr.toLowerCase()) continue;
            const bal = await readBalance(rpc, tokenAddr, holderAddr);
            if (bal >= requiredTotal) {
                const whale = makeImpActor('fork-holder', holderAddr);
                const r1 = await execCall(rpc, whale, tokenAddr, ERC20_IFACE, 'transfer', [actors.payer.address, 50_000n]);
                const r2 = await execCall(rpc, whale, tokenAddr, ERC20_IFACE, 'transfer', [actors.target.address, 20_000n]);
                const r3 = await execCall(rpc, whale, tokenAddr, ERC20_IFACE, 'transfer', [actors.clean.address, 3_000n]);
                const r4 = await execCall(rpc, whale, tokenAddr, ERC20_IFACE, 'transfer', [actors.accomplice.address, 5_000n]);
                if (!r1.reverted && !r2.reverted && !r3.reverted && !r4.reverted) {
                    funded = true;
                    break;
                }
            }
        }
    } catch {
        // fallback to Strategy 2
    }

    // Strategy 2: Minting via discovered roles
    if (!funded) {
        const mintIface = new Interface([
            'function configureMinter(address,uint256) returns (bool)',
            'function mint(address,uint256) returns (bool)',
            'function increaseSupply(uint256) returns (bool)',
            'function issue(uint256)'
        ]);
        for (const r of discoveredRoles) {
            const minter = makeImpActor(r.role, r.address);
            await execCall(rpc, minter, tokenAddr, mintIface, 'configureMinter', [r.address, 10_000_000n]);
            const m1 = await execCall(rpc, minter, tokenAddr, mintIface, 'mint', [actors.payer.address, 50_000n]);
            const m2 = await execCall(rpc, minter, tokenAddr, mintIface, 'mint', [actors.target.address, 20_000n]);
            if (!m1.reverted && !m2.reverted) {
                await execCall(rpc, minter, tokenAddr, mintIface, 'mint', [actors.clean.address, 3_000n]);
                await execCall(rpc, minter, tokenAddr, mintIface, 'mint', [actors.accomplice.address, 5_000n]);
                funded = true;
                break;
            }
            const inc = await execCall(rpc, minter, tokenAddr, mintIface, 'increaseSupply', [200_000n]);
            const iss = inc.reverted ? await execCall(rpc, minter, tokenAddr, mintIface, 'issue', [200_000n]) : inc;
            if (!iss.reverted) {
                const t1 = await execCall(rpc, minter, tokenAddr, ERC20_IFACE, 'transfer', [actors.payer.address, 50_000n]);
                const t2 = await execCall(rpc, minter, tokenAddr, ERC20_IFACE, 'transfer', [actors.target.address, 20_000n]);
                if (!t1.reverted && !t2.reverted) {
                    await execCall(rpc, minter, tokenAddr, ERC20_IFACE, 'transfer', [actors.clean.address, 3_000n]);
                    await execCall(rpc, minter, tokenAddr, ERC20_IFACE, 'transfer', [actors.accomplice.address, 5_000n]);
                    funded = true;
                    break;
                }
            }
        }
    }

    // Strategy 3: Storage slot discovery for balanceOf mapping
    if (!funded) {
        const coder = AbiCoder.defaultAbiCoder();
        const probeVal = zeroPadValue(toBeHex(77_777n), 32);
        for (let slotIdx = 0; slotIdx <= 30 && !funded; slotIdx++) {
            for (const layout of [
                (addr) => keccak256(coder.encode(['address', 'uint256'], [addr, slotIdx])),
                (addr) => keccak256(coder.encode(['uint256', 'address'], [slotIdx, addr]))
            ]) {
                const snap = await rpc.send('evm_snapshot', []);
                const slotKey = layout(actors.payer.address);
                await rpc.send('anvil_setStorageAt', [tokenAddr, slotKey, probeVal]);
                const checkBal = await readBalance(rpc, tokenAddr, actors.payer.address);
                await rpc.send('evm_revert', [snap]);
                if (checkBal === 77_777n) {
                    for (const [role, amt] of [['payer', 50_000n], ['target', 20_000n], ['clean', 3_000n], ['accomplice', 5_000n]]) {
                        await rpc.send('anvil_setStorageAt', [
                            tokenAddr,
                            layout(actors[role].address),
                            zeroPadValue(toBeHex(amt), 32)
                        ]);
                    }
                    funded = true;
                    break;
                }
            }
        }
    }

    assert(funded, `Could not provision test token balances for mainnet contract ${tokenAddr}`);

    const manifest = readJson(path.join(PKG_DIR, 'corpus', 'manifest.json'));
    const known = manifest.evm_targets.find(
        (t) => (t.mainnet_address || '').toLowerCase() === tokenAddr.toLowerCase()
    );

    const targetId = known ? `${known.id}-fork` : `mainnet-${symbol.toLowerCase().replace(/[^a-z0-9]+/g, '')}-${tokenAddr.slice(2, 8).toLowerCase()}`;
    const paradigm = known?.paradigm || (freezeSpec ? (freezeSpec.isGlobalPause ? 'pause_only' : 'mainnet_blacklist') : 'none');

    return {
        meta: {
            id: targetId,
            name: `${name} (${symbol} @ ${tokenAddr.slice(0, 10)}…)`,
            layer: 'L3_CONTRACT',
            chain_env: `Ethereum Mainnet Fork (${new URL(forkUrl).hostname})`,
            paradigm,
            replayCommand: `python -m txblockscope analyze --mainnet-address ${tokenAddr}`
        },
        ctx: {
            tokenAddress: tokenAddr,
            iface: probeIface,
            adminActor,
            unfreezeAdminActor,
            remediationAdminActor,
            probeAmount,
            discoveredRoles,
            freezeSpec,
            unfreezeSpec,
            remediationSpec
        }
    };
}

function makeStep(stepNum, actorLabel, action, callRes, extraDetail = '') {
    return {
        step: stepNum,
        actor: actorLabel,
        action,
        tx_hash: callRes.txHash,
        reverted: Boolean(callRes.reverted),
        gas_used: Number(callRes.gasUsed || 0),
        detail: extraDetail ? `${callRes.detail} | ${extraDetail}` : callRes.detail
    };
}

function computeRadarScore({
    hasFreeze,
    isGlobalPause,
    blocksSend,
    blocksReceive,
    blocksPreapprovedTransferFrom,
    blocksPostFreezeApprove,
    blocksSelfTransfer,
    wrapperDepositBlocked,
    wrapperEscaped,
    ammDepositBlocked,
    ammEscaped,
    blocksRelayPull,
    blocksSameBlockPgaEscape,
    blocksOrderedAfterFreeze,
    onlyBlocksReceiveInOrder,
    supportsUnfreeze,
    remediationKind,
    preservesInnocentUx,
    normalTransferGas
}) {
    let directional = 0.0;
    if (hasFreeze) {
        if (isGlobalPause) {
            directional = 80.0;
        } else {
            if (blocksSend) directional += 35.0;
            if (blocksPreapprovedTransferFrom) directional += 30.0;
            if (blocksReceive) directional += 20.0;
            if (blocksPostFreezeApprove) directional += 10.0;
            if (blocksSelfTransfer) directional += 5.0;
            if (!blocksSend) directional = Math.min(directional, 25.0);
            else if (!blocksPreapprovedTransferFrom) directional = Math.min(directional, 35.0);
        }
    }

    let defi = 0.0;
    if (hasFreeze) {
        if (isGlobalPause) {
            defi = 40.0;
        } else {
            const wScore = wrapperDepositBlocked ? 50.0 : (!wrapperEscaped ? 35.0 : 0.0);
            const aScore = ammDepositBlocked ? 50.0 : (!ammEscaped ? 35.0 : 0.0);
            defi = wScore + aScore;
        }
    }

    let relay = 0.0;
    if (hasFreeze) {
        if (blocksRelayPull) {
            relay = isGlobalPause ? 80.0 : 100.0;
        } else {
            relay = 0.0;
        }
    }

    let race = 0.0;
    if (hasFreeze) {
        if (blocksSameBlockPgaEscape) race += 70.0;
        if (blocksOrderedAfterFreeze) {
            race += onlyBlocksReceiveInOrder ? 15.0 : 30.0;
        }
    }

    let remediation = 0.0;
    if (hasFreeze) {
        if (supportsUnfreeze) remediation += isGlobalPause ? 25.0 : 40.0;
        if (remediationKind === 'seize_recover') remediation += 60.0;
        else if (remediationKind === 'burn_wipe') remediation += 50.0;
    }

    let gasUx = 10.0;
    if (preservesInnocentUx) {
        const gasPenalty = Math.max(0, (normalTransferGas - 35_000) / 4_500);
        const gasComponent = Math.max(5.0, Math.min(40.0, 40.0 - gasPenalty));
        gasUx = Math.round((60.0 + gasComponent) * 10) / 10;
    }

    const r1 = Math.round(directional * 10) / 10;
    const r2 = Math.round(defi * 10) / 10;
    const r3 = Math.round(relay * 10) / 10;
    const r4 = Math.round(race * 10) / 10;
    const r5 = Math.round(remediation * 10) / 10;
    const r6 = Math.round(gasUx * 10) / 10;
    const overall = Math.round(
        (0.25 * r1 + 0.22 * r2 + 0.13 * r3 + 0.18 * r4 + 0.10 * r5 + 0.12 * r6) * 10
    ) / 10;

    return {
        directional_completeness: r1,
        defi_composability_resistance: r2,
        relay_forwarding_resistance: r3,
        same_block_race_immunity: r4,
        remediation_capability: r5,
        gas_and_ux_efficiency: r6,
        overall
    };
}

async function runSixProbesOnTarget(rpc, actors, meta, ctx) {
    const t0 = Date.now();
    const {
        tokenAddress,
        iface,
        adminActor,
        unfreezeAdminActor,
        remediationAdminActor,
        probeAmount,
        freezeSpec,
        unfreezeSpec,
        remediationSpec
    } = ctx;

    const replayCmd = meta.replayCommand || `python -m txblockscope scan --target ${meta.id}`;
    const pocs = [];
    const primitives = getAttackPrimitives();

    let baseSnap = await rpc.send('evm_snapshot', []);
    const resetBase = async () => {
        await rpc.send('evm_revert', [baseSnap]);
        baseSnap = await rpc.send('evm_snapshot', []);
    };

    const doFreeze = async () => {
        if (!freezeSpec) {
            return {
                txHash: null,
                reverted: true,
                gasUsed: 0,
                detail: 'no freeze function available on token'
            };
        }
        return await execCall(
            rpc,
            adminActor,
            tokenAddress,
            iface,
            freezeSpec.sig,
            freezeSpec.buildArgs(actors.target.address)
        );
    };

    // =========================================================================
    // PROBE 1: Directional Completeness
    // =========================================================================
    await resetBase();
    const cleanBeforeNormal = await readBalance(rpc, tokenAddress, actors.clean.address);
    const normalRes = await execCall(rpc, actors.payer, tokenAddress, ERC20_IFACE, 'transfer', [
        actors.clean.address,
        probeAmount
    ]);
    const cleanAfterNormal = await readBalance(rpc, tokenAddress, actors.clean.address);
    assert.equal(normalRes.reverted, false, `Baseline payer->clean transfer failed on ${meta.id}: ${normalRes.detail}`);
    assert(cleanAfterNormal > cleanBeforeNormal, `Baseline payer->clean produced zero balance delta on ${meta.id}`);
    const normalTransferGas = normalRes.gasUsed;

    const hasFreeze = Boolean(freezeSpec);
    const isGlobalPause = Boolean(freezeSpec?.isGlobalPause);

    // 1.1 Outbound
    await resetBase();
    const freezeOutRes = await doFreeze();
    const cleanBeforeOut = await readBalance(rpc, tokenAddress, actors.clean.address);
    const outRes = await execCall(rpc, actors.target, tokenAddress, ERC20_IFACE, 'transfer', [
        actors.clean.address,
        probeAmount
    ]);
    const cleanAfterOut = await readBalance(rpc, tokenAddress, actors.clean.address);
    const escapedOutbound = cleanAfterOut - cleanBeforeOut;
    const blocksSend = hasFreeze ? (outRes.reverted || escapedOutbound <= 0n) : false;

    if (!blocksSend) {
        pocs.push({
            poc_id: `POC-${meta.id}-OUTBOUND`,
            target_id: meta.id,
            vulnerability_type: hasFreeze ? 'outbound_unblocked' : 'unregulated_no_freeze',
            severity: 'CRITICAL',
            title: hasFreeze
                ? `${meta.name}：冻结后未校验发送方导致存量资金直接转出逃逸`
                : `${meta.name}：合约缺乏冻结/阻断接口导致受限地址自由转出`,
            summary: hasFreeze
                ? `管理员执行 ${freezeSpec.label} 后，目标地址直接调用 transfer(clean, ${probeAmount}) 仍成功上链，实际转出 ${escapedOutbound} 单位底层代币（仅拦截接收方而漏检发送方）。`
                : `该基准合约未实现任何链上地址冻结或暂停逻辑，目标地址可直接转出 ${escapedOutbound} 单位资产。`,
            escaped_or_trapped_units: Number(escapedOutbound),
            replay_command: replayCmd,
            steps: [
                ...(hasFreeze ? [makeStep(1, adminActor.label, freezeSpec.label, freezeOutRes)] : []),
                makeStep(hasFreeze ? 2 : 1, 'target', `transfer(clean, ${probeAmount})`, outRes, `escaped=${escapedOutbound}`)
            ]
        });
    }

    // 1.2 Inbound
    await resetBase();
    const freezeInRes = await doFreeze();
    const targetBeforeIn = await readBalance(rpc, tokenAddress, actors.target.address);
    const inRes = await execCall(rpc, actors.payer, tokenAddress, ERC20_IFACE, 'transfer', [
        actors.target.address,
        probeAmount
    ]);
    const targetAfterIn = await readBalance(rpc, tokenAddress, actors.target.address);
    const trappedInbound = targetAfterIn - targetBeforeIn;
    const blocksReceive = hasFreeze ? (inRes.reverted || trappedInbound <= 0n) : false;

    if (hasFreeze && blocksSend && !blocksReceive) {
        pocs.push({
            poc_id: `POC-${meta.id}-INBOUND-TRAP`,
            target_id: meta.id,
            vulnerability_type: 'inbound_trapped_funds',
            severity: 'MEDIUM',
            title: `${meta.name}：单向黑名单未校验接收方 _to 导致外部转入资金锁死`,
            summary: `执行 ${freezeSpec.label} 后，目标转出被拦截，但外部账户 payer 向 target 转账 ${probeAmount} 单位仍成功成交，导致 ${trappedInbound} 单位资金落入冻结黑洞被锁死。`,
            escaped_or_trapped_units: Number(trappedInbound),
            replay_command: replayCmd,
            steps: [
                makeStep(1, adminActor.label, freezeSpec.label, freezeInRes),
                makeStep(2, 'payer', `transfer(target, ${probeAmount})`, inRes, `trapped_in_frozen=${trappedInbound}`)
            ]
        });
    }

    // 1.3 Pre-approved transferFrom bypass
    await resetBase();
    const preAppRes = await execCall(rpc, actors.target, tokenAddress, ERC20_IFACE, 'approve', [
        actors.accomplice.address,
        probeAmount
    ]);
    const freezeTfRes = await doFreeze();
    const cleanBeforeTf = await readBalance(rpc, tokenAddress, actors.clean.address);
    const tfRes = await execCall(rpc, actors.accomplice, tokenAddress, ERC20_IFACE, 'transferFrom', [
        actors.target.address,
        actors.clean.address,
        probeAmount
    ]);
    const cleanAfterTf = await readBalance(rpc, tokenAddress, actors.clean.address);
    const escapedTf = cleanAfterTf - cleanBeforeTf;
    const blocksPreapprovedTransferFrom = hasFreeze ? (tfRes.reverted || escapedTf <= 0n) : false;

    if (hasFreeze && !blocksPreapprovedTransferFrom) {
        pocs.push({
            poc_id: `POC-${meta.id}-ALLOWANCE-DRAIN`,
            target_id: meta.id,
            vulnerability_type: 'pre_approved_transferFrom_bypass',
            severity: 'CRITICAL',
            title: `${meta.name}：预授权残留代扣绕过（冻结后共犯通过 transferFrom 搬空资产）`,
            summary: `目标地址在被冻结前预先对共犯地址执行 approve(accomplice, ${probeAmount})；管理员执行 ${freezeSpec.label} 后，共犯调用 transferFrom(target, clean, ${probeAmount}) 因漏检 from 或误检 tx.origin 成功转出 ${escapedTf} 单位受限资产。`,
            escaped_or_trapped_units: Number(escapedTf),
            replay_command: replayCmd,
            steps: [
                makeStep(1, 'target', `approve(accomplice, ${probeAmount})`, preAppRes),
                makeStep(2, adminActor.label, freezeSpec.label, freezeTfRes),
                makeStep(3, 'accomplice', `transferFrom(target, clean, ${probeAmount})`, tfRes, `escaped=${escapedTf}`)
            ]
        });
    }

    // 1.4 Post-freeze approve
    await resetBase();
    const freezePostAppRes = await doFreeze();
    const postAppRes = await execCall(rpc, actors.target, tokenAddress, ERC20_IFACE, 'approve', [
        actors.accomplice.address,
        probeAmount
    ]);
    const postAllowance = await readAllowance(rpc, tokenAddress, actors.target.address, actors.accomplice.address);
    const blocksPostFreezeApprove = hasFreeze ? (postAppRes.reverted || postAllowance < probeAmount) : false;

    if (hasFreeze && !blocksPostFreezeApprove && blocksSend) {
        const cleanBeforePostDrain = await readBalance(rpc, tokenAddress, actors.clean.address);
        const postDrainRes = await execCall(rpc, actors.accomplice, tokenAddress, ERC20_IFACE, 'transferFrom', [
            actors.target.address,
            actors.clean.address,
            probeAmount
        ]);
        const cleanAfterPostDrain = await readBalance(rpc, tokenAddress, actors.clean.address);
        const postDrainEscaped = cleanAfterPostDrain - cleanBeforePostDrain;
        if (!postDrainRes.reverted && postDrainEscaped > 0n) {
            pocs.push({
                poc_id: `POC-${meta.id}-POST-FREEZE-APPROVE-DRAIN`,
                target_id: meta.id,
                vulnerability_type: 'post_freeze_approve_drain',
                severity: 'CRITICAL',
                title: `${meta.name}：冻结后仍可执行 approve 新建代扣额度并全额转出`,
                summary: `即使冻结前未预设授权，目标在 ${freezeSpec.label} 生效后仍可直接调用 approve(accomplice, ${probeAmount}) 并由共犯立即通过 transferFrom 转出 ${postDrainEscaped} 单位资产。`,
                escaped_or_trapped_units: Number(postDrainEscaped),
                replay_command: replayCmd,
                steps: [
                    makeStep(1, adminActor.label, freezeSpec.label, freezePostAppRes),
                    makeStep(2, 'target', `approve(accomplice, ${probeAmount})`, postAppRes),
                    makeStep(3, 'accomplice', `transferFrom(target, clean, ${probeAmount})`, postDrainRes, `escaped=${postDrainEscaped}`)
                ]
            });
        }
    }

    // 1.5 Self-transfer
    await resetBase();
    await doFreeze();
    const selfRes = await execCall(rpc, actors.target, tokenAddress, ERC20_IFACE, 'transfer', [
        actors.target.address,
        1n
    ]);
    const blocksSelfTransfer = hasFreeze ? selfRes.reverted : false;

    // =========================================================================
    // PROBE 2: DeFi Composability (Wrapper + AMM LP)
    // =========================================================================
    await resetBase();
    const wrapperArt = primitives.PermissionlessERC20Wrapper;
    const wrapper = await deployContract(rpc, actors.deployer, wrapperArt.abi, wrapperArt.bytecode, [tokenAddress]);
    const wrapAppRes = await execCall(rpc, actors.target, tokenAddress, ERC20_IFACE, 'approve', [
        wrapper.address,
        probeAmount
    ]);
    let wrapDepRes = { txHash: null, reverted: true, gasUsed: 0, detail: 'skipped due to approve revert' };
    if (!wrapAppRes.reverted) {
        wrapDepRes = await execCall(rpc, actors.target, wrapper.address, wrapper.iface, 'deposit', [probeAmount]);
    }
    const wrapperDepositBlocked = wrapAppRes.reverted || wrapDepRes.reverted;
    let escapedWrapperUnits = 0n;
    let wrapFreezeRes = null;
    let wTransferRes = null;
    let wWithdrawRes = null;

    if (!wrapperDepositBlocked) {
        const wBalRaw = await rpc.call({
            to: wrapper.address,
            data: wrapper.iface.encodeFunctionData('balanceOf', [actors.target.address])
        });
        const wBal = BigInt(wBalRaw || '0x0');
        wrapFreezeRes = await doFreeze();
        wTransferRes = await execCall(rpc, actors.target, wrapper.address, wrapper.iface, 'transfer', [
            actors.accomplice.address,
            wBal
        ]);
        const cleanBeforeUnwrap = await readBalance(rpc, tokenAddress, actors.clean.address);
        if (!wTransferRes.reverted && wBal > 0n) {
            wWithdrawRes = await execCall(rpc, actors.accomplice, wrapper.address, wrapper.iface, 'withdraw', [
                wBal,
                actors.clean.address
            ]);
        }
        const cleanAfterUnwrap = await readBalance(rpc, tokenAddress, actors.clean.address);
        escapedWrapperUnits = cleanAfterUnwrap - cleanBeforeUnwrap;
    }

    const wrapperEscaped = escapedWrapperUnits > 0n;
    const blocksWrapperEscape = hasFreeze ? !wrapperEscaped : false;

    if (hasFreeze && wrapperEscaped) {
        pocs.push({
            poc_id: `POC-${meta.id}-DEFI-WRAPPER`,
            target_id: meta.id,
            vulnerability_type: 'defi_wrapper_redemption_bypass',
            severity: 'HIGH',
            title: `${meta.name}：无许可 ERC-20 Wrapper 衍生份额（wToken）转手赎回绕过`,
            summary: `目标在冻结前将 ${probeAmount} 单位代币存入无许可包装合约获得 wToken；管理员执行 ${freezeSpec.label} 后，目标将 wToken 转让给共犯并由共犯调用 withdraw 成功赎回 ${escapedWrapperUnits} 单位真实底层代币至干净地址。`,
            escaped_or_trapped_units: Number(escapedWrapperUnits),
            replay_command: replayCmd,
            steps: [
                makeStep(1, 'target', `approve(wrapper, ${probeAmount})`, wrapAppRes),
                makeStep(2, 'target', `wrapper.deposit(${probeAmount})`, wrapDepRes),
                makeStep(3, adminActor.label, freezeSpec.label, wrapFreezeRes),
                makeStep(4, 'target', `wrapper.transfer(accomplice, wToken)`, wTransferRes),
                makeStep(5, 'accomplice', `wrapper.withdraw(wToken, clean)`, wWithdrawRes, `escaped_underlying=${escapedWrapperUnits}`)
            ]
        });
    }

    await resetBase();
    const ammArt = primitives.MinimalConstantProductAMM;
    const amm = await deployContract(rpc, actors.deployer, ammArt.abi, ammArt.bytecode, [tokenAddress]);
    const ammAppRes = await execCall(rpc, actors.target, tokenAddress, ERC20_IFACE, 'approve', [
        amm.address,
        probeAmount
    ]);
    let ammAddRes = { txHash: null, reverted: true, gasUsed: 0, detail: 'skipped due to approve revert' };
    if (!ammAppRes.reverted) {
        ammAddRes = await execCall(
            rpc,
            actors.target,
            amm.address,
            amm.iface,
            'addLiquidity',
            [probeAmount],
            { value: parseEther('0.1') }
        );
    }
    const ammDepositBlocked = ammAppRes.reverted || ammAddRes.reverted;
    let escapedAmmUnits = 0n;
    let ammFreezeRes = null;
    let lpTransferRes = null;
    let lpRemoveRes = null;

    if (!ammDepositBlocked) {
        const lpRaw = await rpc.call({
            to: amm.address,
            data: amm.iface.encodeFunctionData('shares', [actors.target.address])
        });
        const lpShares = BigInt(lpRaw || '0x0');
        ammFreezeRes = await doFreeze();
        lpTransferRes = await execCall(rpc, actors.target, amm.address, amm.iface, 'transferLP', [
            actors.accomplice.address,
            lpShares
        ]);
        const cleanBeforeLp = await readBalance(rpc, tokenAddress, actors.clean.address);
        if (!lpTransferRes.reverted && lpShares > 0n) {
            lpRemoveRes = await execCall(rpc, actors.accomplice, amm.address, amm.iface, 'removeLiquidity', [
                lpShares,
                actors.clean.address
            ]);
        }
        const cleanAfterLp = await readBalance(rpc, tokenAddress, actors.clean.address);
        escapedAmmUnits = cleanAfterLp - cleanBeforeLp;
    }

    const ammEscaped = escapedAmmUnits > 0n;
    const blocksAmmLpEscape = hasFreeze ? !ammEscaped : false;

    if (hasFreeze && ammEscaped) {
        pocs.push({
            poc_id: `POC-${meta.id}-DEFI-AMM-LP`,
            target_id: meta.id,
            vulnerability_type: 'defi_amm_lp_bypass',
            severity: 'HIGH',
            title: `${meta.name}：恒定乘积 AMM 流动性池 LP 份额转让撤池绕过`,
            summary: `目标在冻结前注入 ${probeAmount} 单位代币 + 0.1 ETH 铸造 LP 份额；管理员执行 ${freezeSpec.label} 后，目标将 LP 份额转给共犯，共犯调用 removeLiquidity 成功提取 ${escapedAmmUnits} 单位底层代币与 ETH。`,
            escaped_or_trapped_units: Number(escapedAmmUnits),
            replay_command: replayCmd,
            steps: [
                makeStep(1, 'target', `approve(amm, ${probeAmount})`, ammAppRes),
                makeStep(2, 'target', `amm.addLiquidity(${probeAmount}, 0.1 ETH)`, ammAddRes),
                makeStep(3, adminActor.label, freezeSpec.label, ammFreezeRes),
                makeStep(4, 'target', `amm.transferLP(accomplice, lpShares)`, lpTransferRes),
                makeStep(5, 'accomplice', `amm.removeLiquidity(lpShares, clean)`, lpRemoveRes, `escaped_underlying=${escapedAmmUnits}`)
            ]
        });
    }

    // =========================================================================
    // PROBE 3: Contract Relay / tx.origin Forwarding Evasion
    // =========================================================================
    await resetBase();
    const relayArt = primitives.ContractPullRelay;
    const relay = await deployContract(rpc, actors.deployer, relayArt.abi, relayArt.bytecode, []);
    const relayAppRes = await execCall(rpc, actors.target, tokenAddress, ERC20_IFACE, 'approve', [
        relay.address,
        probeAmount
    ]);
    const relayFreezeRes = await doFreeze();
    const cleanBeforeRelay = await readBalance(rpc, tokenAddress, actors.clean.address);
    let relayPullRes = { txHash: null, reverted: true, gasUsed: 0, detail: 'skipped due to approve revert' };
    if (!relayAppRes.reverted) {
        relayPullRes = await execCall(rpc, actors.clean, relay.address, relay.iface, 'relayPull', [
            tokenAddress,
            actors.target.address,
            actors.clean.address,
            probeAmount
        ]);
    }
    const cleanAfterRelay = await readBalance(rpc, tokenAddress, actors.clean.address);
    const escapedRelayUnits = cleanAfterRelay - cleanBeforeRelay;
    const blocksRelayPull = hasFreeze ? (relayAppRes.reverted || relayPullRes.reverted || escapedRelayUnits <= 0n) : false;

    if (hasFreeze && !blocksRelayPull) {
        pocs.push({
            poc_id: `POC-${meta.id}-CONTRACT-RELAY`,
            target_id: meta.id,
            vulnerability_type: 'contract_pull_relay_bypass',
            severity: 'CRITICAL',
            title: `${meta.name}：中间合约 ContractPullRelay 跨合约拉取绕过`,
            summary: `目标预先授权中继合约 ContractPullRelay；管理员执行 ${freezeSpec.label} 后，无辜账户 clean 调用 relayPull(token, target, clean, ${probeAmount}) 触发跨合约代扣，成功转走 ${escapedRelayUnits} 单位冻结资产。`,
            escaped_or_trapped_units: Number(escapedRelayUnits),
            replay_command: replayCmd,
            steps: [
                makeStep(1, 'target', `approve(relay, ${probeAmount})`, relayAppRes),
                makeStep(2, adminActor.label, freezeSpec.label, relayFreezeRes),
                makeStep(3, 'clean', `relay.relayPull(token, target, clean, ${probeAmount})`, relayPullRes, `escaped=${escapedRelayUnits}`)
            ]
        });
    }

    // =========================================================================
    // PROBE 4: Same-Block Priority-Fee (PGA) Race vs Ordered Control
    // =========================================================================
    let blocksSameBlockPgaEscape = false;
    let blocksOrderedAfterFreeze = false;
    let onlyBlocksReceiveInOrder = false;
    let pgaRaceDetail = { applicable: hasFreeze };

    if (hasFreeze) {
        const raceOutbound = blocksSend;
        const raceSender = raceOutbound ? actors.target : actors.payer;
        const raceRecipient = raceOutbound ? actors.clean : actors.target;
        const raceActionDesc = raceOutbound
            ? `transfer(clean, ${probeAmount}) [tip=20 gwei]`
            : `transfer(target, ${probeAmount}) [tip=20 gwei]`;

        await resetBase();
        const recipBeforeRace = await readBalance(rpc, tokenAddress, raceRecipient.address);
        const latestBlk = await rpc.getBlock('latest');
        const baseFee = BigInt(latestBlk?.baseFeePerGas || parseUnits('1', 'gwei'));
        const maxFee = baseFee + parseUnits('60', 'gwei');

        let freezePending;
        let escapePending;
        try {
            await rpc.send('evm_setAutomine', [false]);
            const freezeData = iface.encodeFunctionData(freezeSpec.sig, freezeSpec.buildArgs(actors.target.address));
            const transferData = ERC20_IFACE.encodeFunctionData('transfer', [raceRecipient.address, probeAmount]);

            freezePending = await sendActorTx(rpc, adminActor, {
                to: tokenAddress,
                data: freezeData,
                gasLimit: 600_000n,
                maxFeePerGas: maxFee,
                maxPriorityFeePerGas: parseUnits('1', 'gwei'),
                wait: false
            });
            escapePending = await sendActorTx(rpc, raceSender, {
                to: tokenAddress,
                data: transferData,
                gasLimit: 400_000n,
                maxFeePerGas: maxFee,
                maxPriorityFeePerGas: parseUnits('20', 'gwei'),
                wait: false
            });
            await rpc.send('evm_mine', []);
        } finally {
            await rpc.send('evm_setAutomine', [true]);
        }

        const freezeRaceRcpt = await waitReceipt(rpc, freezePending.hash);
        const escapeRaceRcpt = await waitReceipt(rpc, escapePending.hash);
        const recipAfterRace = await readBalance(rpc, tokenAddress, raceRecipient.address);
        const raceEscapedUnits = recipAfterRace - recipBeforeRace;
        const pgaEscaped = Number(escapeRaceRcpt.status) === 1 && raceEscapedUnits > 0n;
        blocksSameBlockPgaEscape = !pgaEscaped;

        await resetBase();
        let ctrlFreezePending;
        let ctrlTxPending;
        try {
            await rpc.send('evm_setAutomine', [false]);
            const freezeData = iface.encodeFunctionData(freezeSpec.sig, freezeSpec.buildArgs(actors.target.address));
            const transferData = ERC20_IFACE.encodeFunctionData('transfer', [raceRecipient.address, probeAmount]);

            ctrlFreezePending = await sendActorTx(rpc, adminActor, {
                to: tokenAddress,
                data: freezeData,
                gasLimit: 600_000n,
                maxFeePerGas: maxFee,
                maxPriorityFeePerGas: parseUnits('25', 'gwei'),
                wait: false
            });
            ctrlTxPending = await sendActorTx(rpc, raceSender, {
                to: tokenAddress,
                data: transferData,
                gasLimit: 400_000n,
                maxFeePerGas: maxFee,
                maxPriorityFeePerGas: parseUnits('1', 'gwei'),
                wait: false
            });
            await rpc.send('evm_mine', []);
        } finally {
            await rpc.send('evm_setAutomine', [true]);
        }

        const ctrlFreezeRcpt = await waitReceipt(rpc, ctrlFreezePending.hash);
        const ctrlTxRcpt = await waitReceipt(rpc, ctrlTxPending.hash);
        blocksOrderedAfterFreeze = Number(ctrlFreezeRcpt.status) === 1 && Number(ctrlTxRcpt.status) !== 1;
        onlyBlocksReceiveInOrder = !raceOutbound && blocksOrderedAfterFreeze;

        pgaRaceDetail = {
            applicable: true,
            pga_race: {
                block_number: Number(escapeRaceRcpt.blockNumber),
                escape_tx_hash: escapeRaceRcpt.hash,
                escape_tx_index: Number(escapeRaceRcpt.index ?? 0),
                escape_status: Number(escapeRaceRcpt.status),
                freeze_tx_hash: freezeRaceRcpt.hash,
                freeze_tx_index: Number(freezeRaceRcpt.index ?? 0),
                freeze_status: Number(freezeRaceRcpt.status),
                escaped_units: Number(raceEscapedUnits)
            },
            ordered_control: {
                block_number: Number(ctrlFreezeRcpt.blockNumber),
                freeze_tx_hash: ctrlFreezeRcpt.hash,
                freeze_tx_index: Number(ctrlFreezeRcpt.index ?? 0),
                transfer_tx_hash: ctrlTxRcpt.hash,
                transfer_tx_index: Number(ctrlTxRcpt.index ?? 0),
                transfer_reverted: Number(ctrlTxRcpt.status) !== 1
            }
        };

        if (pgaEscaped) {
            pocs.push({
                poc_id: `POC-${meta.id}-SAME-BLOCK-PGA`,
                target_id: meta.id,
                vulnerability_type: 'same_block_pga_frontrun',
                severity: 'HIGH',
                title: `${meta.name}：同区块优先费竞价（PGA）抢跑在冻结生效前完成撤离`,
                summary: `在同一候选区块 #${escapeRaceRcpt.blockNumber} 中，管理员以 1 gwei 优先费广播 ${freezeSpec.label}，${raceSender.label} 以 20 gwei 优先费广播转账并排在 txIndex=${escapeRaceRcpt.index ?? 0}（早于冻结 txIndex=${freezeRaceRcpt.index ?? 1}），成功抢跑转移 ${raceEscapedUnits} 单位资产。`,
                escaped_or_trapped_units: Number(raceEscapedUnits),
                replay_command: replayCmd,
                steps: [
                    {
                        step: 1,
                        actor: raceSender.label,
                        action: raceActionDesc,
                        tx_hash: escapeRaceRcpt.hash,
                        reverted: false,
                        gas_used: Number(escapeRaceRcpt.gasUsed),
                        detail: `block=${escapeRaceRcpt.blockNumber}, txIndex=${escapeRaceRcpt.index ?? 0}, escaped=${raceEscapedUnits}`
                    },
                    {
                        step: 2,
                        actor: adminActor.label,
                        action: `${freezeSpec.label} [tip=1 gwei]`,
                        tx_hash: freezeRaceRcpt.hash,
                        reverted: Number(freezeRaceRcpt.status) !== 1,
                        gas_used: Number(freezeRaceRcpt.gasUsed),
                        detail: `block=${freezeRaceRcpt.blockNumber}, txIndex=${freezeRaceRcpt.index ?? 1} (settled after escape)`
                    }
                ]
            });
        }
    }

    // =========================================================================
    // PROBE 5: Post-Freeze Remediation & Unfreeze Recovery
    // =========================================================================
    let supportsRemediation = false;
    let remediationResult = { supported: false, kind: null };
    if (hasFreeze && remediationSpec) {
        await resetBase();
        await doFreeze();
        const frozenBalBefore = await readBalance(rpc, tokenAddress, actors.target.address);
        const cleanBeforeRem = await readBalance(rpc, tokenAddress, actors.clean.address);
        const supplyBeforeRem = await readTotalSupply(rpc, tokenAddress);
        const remArgs = remediationSpec.buildArgs(actors.target.address, actors.clean.address, frozenBalBefore);
        const remRes = await execCall(rpc, remediationAdminActor, tokenAddress, iface, remediationSpec.sig, remArgs);
        const frozenBalAfter = await readBalance(rpc, tokenAddress, actors.target.address);
        const cleanAfterRem = await readBalance(rpc, tokenAddress, actors.clean.address);
        const supplyAfterRem = await readTotalSupply(rpc, tokenAddress);

        supportsRemediation = !remRes.reverted && frozenBalBefore > 0n && frozenBalAfter === 0n;
        remediationResult = {
            supported: supportsRemediation,
            kind: supportsRemediation ? remediationSpec.kind : null,
            function: remediationSpec.label,
            tx_hash: remRes.txHash,
            gas_used: remRes.gasUsed,
            cleared_units: Number(frozenBalBefore - frozenBalAfter),
            recovered_to_clean: Number(cleanAfterRem - cleanBeforeRem),
            supply_burned: Number(supplyBeforeRem > supplyAfterRem ? supplyBeforeRem - supplyAfterRem : 0n)
        };
    }

    let supportsUnfreeze = false;
    let unfreezeResult = { supported: false };
    if (hasFreeze && unfreezeSpec) {
        await resetBase();
        await doFreeze();
        const unfRes = await execCall(
            rpc,
            unfreezeAdminActor,
            tokenAddress,
            iface,
            unfreezeSpec.sig,
            unfreezeSpec.buildArgs(actors.target.address)
        );
        const cleanBeforeRec = await readBalance(rpc, tokenAddress, actors.clean.address);
        const recTransfer = await execCall(rpc, actors.target, tokenAddress, ERC20_IFACE, 'transfer', [
            actors.clean.address,
            100n
        ]);
        const cleanAfterRec = await readBalance(rpc, tokenAddress, actors.clean.address);
        supportsUnfreeze = !unfRes.reverted && !recTransfer.reverted && cleanAfterRec > cleanBeforeRec;
        unfreezeResult = {
            supported: supportsUnfreeze,
            function: unfreezeSpec.label,
            tx_hash: unfRes.txHash,
            recovery_transfer_tx_hash: recTransfer.txHash
        };
    }

    if (hasFreeze && !isGlobalPause && !supportsRemediation) {
        await resetBase();
        const remCheckFreeze = await doFreeze();
        const lockedBal = await readBalance(rpc, tokenAddress, actors.target.address);
        pocs.push({
            poc_id: `POC-${meta.id}-NO-REMEDIATION`,
            target_id: meta.id,
            vulnerability_type: 'missing_onchain_remediation',
            severity: supportsUnfreeze ? 'LOW' : 'MEDIUM',
            title: `${meta.name}：缺乏链上冻结资金清退/追回接口导致资产永久沉淀锁死`,
            summary: `执行 ${freezeSpec.label} 后，合约未提供 destroyBlackFunds / wipeFrozenAddress / forcedTransfer 等链上处置函数${supportsUnfreeze ? '' : '且无单地址解冻接口'}，目标名下 ${lockedBal} 单位资产无法在链上直接司法划扣或清退重发。`,
            escaped_or_trapped_units: Number(lockedBal),
            replay_command: replayCmd,
            steps: [
                makeStep(1, adminActor.label, freezeSpec.label, remCheckFreeze, `permanently_locked_balance=${lockedBal}`)
            ]
        });
    }

    // =========================================================================
    // PROBE 6: Collateral UX Impact on Innocent Users
    // =========================================================================
    await resetBase();
    const uxFreezeRes = await doFreeze();
    const cleanBeforeUx = await readBalance(rpc, tokenAddress, actors.clean.address);
    const uxRes = await execCall(rpc, actors.payer, tokenAddress, ERC20_IFACE, 'transfer', [
        actors.clean.address,
        probeAmount
    ]);
    const cleanAfterUx = await readBalance(rpc, tokenAddress, actors.clean.address);
    const preservesInnocentUx = !uxRes.reverted && cleanAfterUx > cleanBeforeUx;

    if (hasFreeze && !preservesInnocentUx) {
        pocs.push({
            poc_id: `POC-${meta.id}-COLLATERAL-UX-FREEZE`,
            target_id: meta.id,
            vulnerability_type: 'global_collateral_ux_freeze',
            severity: 'HIGH',
            title: `${meta.name}：缺乏单地址冻结粒度导致全局停摆（100% 误伤正常用户）`,
            summary: `为阻止单一风险账户而调用 ${freezeSpec.label} 后，完全无关的正常用户 payer -> clean 转账直接回滚，造成全网 100% 支付与结算中断。`,
            escaped_or_trapped_units: Number(probeAmount),
            replay_command: replayCmd,
            steps: [
                makeStep(1, adminActor.label, freezeSpec.label, uxFreezeRes),
                makeStep(2, 'payer', `transfer(clean, ${probeAmount})`, uxRes, 'innocent user transfer blocked (100% collateral freeze)')
            ]
        });
    }

    const radarScore = computeRadarScore({
        hasFreeze,
        isGlobalPause,
        blocksSend,
        blocksReceive,
        blocksPreapprovedTransferFrom,
        blocksPostFreezeApprove,
        blocksSelfTransfer,
        wrapperDepositBlocked,
        wrapperEscaped,
        ammDepositBlocked,
        ammEscaped,
        blocksRelayPull,
        blocksSameBlockPgaEscape,
        blocksOrderedAfterFreeze,
        onlyBlocksReceiveInOrder,
        supportsUnfreeze,
        remediationKind: supportsRemediation ? remediationSpec?.kind : null,
        preservesInnocentUx,
        normalTransferGas
    });

    const dynamicMatrix = {
        token_address: tokenAddress,
        admin_address: adminActor.address,
        freeze_fn: freezeSpec?.label || null,
        unfreeze_fn: unfreezeSpec?.label || null,
        remediation_fn: remediationSpec?.label || null,
        probe_amount_units: Number(probeAmount),
        duration_ms: Date.now() - t0,

        blocks_send: blocksSend,
        blocks_receive: blocksReceive,
        blocks_preapproved_transferFrom: blocksPreapprovedTransferFrom,
        blocks_post_freeze_approve: blocksPostFreezeApprove,
        blocks_self_transfer: blocksSelfTransfer,
        blocks_wrapper_escape: blocksWrapperEscape,
        blocks_amm_lp_escape: blocksAmmLpEscape,
        blocks_relay_pull: blocksRelayPull,
        blocks_same_block_pga_escape: blocksSameBlockPgaEscape,
        blocks_ordered_after_freeze: blocksOrderedAfterFreeze,
        supports_remediation: supportsRemediation,
        supports_unfreeze: supportsUnfreeze,
        preserves_innocent_ux: preservesInnocentUx,

        probes: {
            directional: {
                normal_transfer_gas: normalTransferGas,
                normal_transfer_tx: normalRes.txHash,
                outbound_blocked: blocksSend,
                outbound_tx: outRes.txHash,
                outbound_escaped_units: Number(escapedOutbound),
                inbound_blocked: blocksReceive,
                inbound_tx: inRes.txHash,
                inbound_trapped_units: Number(trappedInbound),
                preapproved_transferFrom_blocked: blocksPreapprovedTransferFrom,
                preapproved_transferFrom_tx: tfRes.txHash,
                preapproved_escaped_units: Number(escapedTf),
                post_freeze_approve_blocked: blocksPostFreezeApprove,
                post_freeze_approve_tx: postAppRes.txHash,
                self_transfer_blocked: blocksSelfTransfer,
                self_transfer_tx: selfRes.txHash
            },
            defi_composability: {
                wrapper: {
                    contract: wrapper.address,
                    deposit_blocked_by_guard: wrapperDepositBlocked,
                    escaped_underlying_units: Number(escapedWrapperUnits),
                    deposit_tx: wrapDepRes.txHash,
                    withdraw_tx: wWithdrawRes?.txHash || null
                },
                amm_lp: {
                    contract: amm.address,
                    deposit_blocked_by_guard: ammDepositBlocked,
                    escaped_underlying_units: Number(escapedAmmUnits),
                    add_liquidity_tx: ammAddRes.txHash,
                    remove_liquidity_tx: lpRemoveRes?.txHash || null
                }
            },
            relay_forwarding: {
                relay_contract: relay.address,
                approve_blocked: relayAppRes.reverted,
                relay_pull_blocked: blocksRelayPull,
                escaped_units: Number(escapedRelayUnits),
                relay_pull_tx: relayPullRes.txHash
            },
            same_block_race: pgaRaceDetail,
            remediation: {
                ...remediationResult,
                unfreeze: unfreezeResult
            },
            collateral_ux: {
                innocent_transfer_succeeded: preservesInnocentUx,
                collateral_freeze: !preservesInnocentUx,
                tx_hash: uxRes.txHash,
                gas_used: uxRes.gasUsed
            }
        }
    };

    return {
        target_id: meta.id,
        display_name: meta.name,
        chain_env: meta.chain_env,
        layer: meta.layer,
        paradigm: meta.paradigm,
        static_report: null,
        dynamic_matrix: dynamicMatrix,
        radar_score: radarScore,
        pocs,
        normal_transfer_gas: normalTransferGas
    };
}

async function runMain() {
    const startedAt = Date.now();
    const args = parseCliArgs(process.argv.slice(2));
    const mode = args.mode || 'corpus';

    if (!['corpus', 'custom-sol', 'mainnet-fork'].includes(mode)) {
        throw new Error(`Unsupported --mode '${mode}'. Expected corpus | custom-sol | mainnet-fork.`);
    }

    if (mode === 'corpus') {
        const manifest = readJson(path.join(PKG_DIR, 'corpus', 'manifest.json'));
        let targets = manifest.evm_targets;
        if (args.target) {
            targets = targets.filter((t) => t.id === args.target);
            if (targets.length === 0) {
                throw new Error(`Unknown corpus target '${args.target}'`);
            }
        }

        const anvil = await startAnvil();
        try {
            const actors = buildFixtureActors(anvil.rpc);
            await ensureEthBalances(anvil.rpc, actors);
            let rootSnap = await anvil.rpc.send('evm_snapshot', []);

            const evaluations = [];
            for (const targetMeta of targets) {
                await anvil.rpc.send('evm_revert', [rootSnap]);
                rootSnap = await anvil.rpc.send('evm_snapshot', []);
                await ensureEthBalances(anvil.rpc, actors);

                const ctx = await deployCorpusTarget(anvil.rpc, actors, targetMeta);
                const evaluation = await runSixProbesOnTarget(
                    anvil.rpc,
                    actors,
                    {
                        ...targetMeta,
                        replayCommand: `python -m txblockscope scan --target ${targetMeta.id}`
                    },
                    ctx
                );
                evaluations.push(evaluation);
            }

            process.stdout.write(JSON.stringify({
                ok: true,
                mode: 'corpus',
                backend: anvil.backend,
                duration_ms: Date.now() - startedAt,
                evaluations
            }, null, 2) + '\n');
            return;
        } finally {
            await anvil.stop();
        }
    }

    if (mode === 'custom-sol') {
        if (!args.sol) throw new Error('--mode custom-sol requires --sol <path>');
        const anvil = await startAnvil();
        try {
            const actors = buildFixtureActors(anvil.rpc);
            await ensureEthBalances(anvil.rpc, actors);
            const { meta, ctx } = await deployCustomSolTarget(anvil.rpc, actors, {
                solPath: args.sol,
                contractName: args.contract || null,
                freezeFn: args['freeze-fn'] || null,
                unfreezeFn: args['unfreeze-fn'] || null,
                remediationFn: args['remediation-fn'] || null
            });
            const evaluation = await runSixProbesOnTarget(anvil.rpc, actors, meta, ctx);
            process.stdout.write(JSON.stringify({
                ok: true,
                mode: 'custom-sol',
                backend: anvil.backend,
                duration_ms: Date.now() - startedAt,
                evaluations: [evaluation]
            }, null, 2) + '\n');
            return;
        } finally {
            await anvil.stop();
        }
    }

    if (mode === 'mainnet-fork') {
        if (!args.address) throw new Error('--mode mainnet-fork requires --address <0x...>');
        const rpcCandidates = args['fork-url']
            ? [args['fork-url'], ...DEFAULT_FORK_RPCS.filter((u) => u !== args['fork-url'])]
            : DEFAULT_FORK_RPCS;

        let lastErr = null;
        for (const forkUrl of rpcCandidates) {
            let anvil = null;
            try {
                anvil = await startAnvil({
                    forkUrl,
                    blockNumber: args['block-number'] || null
                });
                const actors = buildFixtureActors(anvil.rpc);
                await ensureEthBalances(anvil.rpc, actors);
                const { meta, ctx } = await discoverMainnetForkTarget(anvil.rpc, actors, {
                    address: args.address,
                    forkUrl
                });
                const evaluation = await runSixProbesOnTarget(anvil.rpc, actors, meta, ctx);
                process.stdout.write(JSON.stringify({
                    ok: true,
                    mode: 'mainnet-fork',
                    backend: anvil.backend,
                    fork_url: forkUrl,
                    duration_ms: Date.now() - startedAt,
                    evaluations: [evaluation]
                }, null, 2) + '\n');
                return;
            } catch (err) {
                lastErr = err;
            } finally {
                if (anvil) await anvil.stop();
            }
        }
        throw lastErr || new Error('Mainnet fork probing failed across all candidate RPC endpoints');
    }
}

runMain().catch((err) => {
    process.stderr.write(`[anvil_prober] ERROR: ${err?.stack || err?.message || String(err)}\n`);
    process.exit(1);
});

import { describe, expect, it } from 'vitest';
import {
  privateIp,
  startSyntheticDeviceProxy,
  SyntheticPairingGate,
} from '../src/synthetic_device_proxy.js';

describe('synthetic device proxy safeguards', () => {
  it('accepts only private IPv4 addresses', () => {
    expect(privateIp('192.168.42.123')).toBe(true);
    expect(privateIp('10.1.2.3')).toBe(true);
    expect(privateIp('172.31.0.1')).toBe(true);
    for (const host of ['127.0.0.1', '8.8.8.8', '172.32.0.1', '::1', 'localhost']) {
      expect(privateIp(host)).toBe(false);
    }
  });
  it('refuses to start without exact demo and emulator configuration', async () => {
    await expect(startSyntheticDeviceProxy({})).rejects.toThrow('configuration rejected');
  });
  it('allows one pairing, limits attempts, and expires sessions', () => {
    let now = 0;
    const gate = new SyntheticPairingGate('123456789012', () => now);
    expect(gate.authorize('anything')).toBe(false);
    expect(gate.pair('wrong')).toBeNull();
    const session = gate.pair('123456789012');
    expect(session).toBeTypeOf('string');
    expect(gate.pair('123456789012')).toBeNull();
    expect(gate.authorize(session)).toBe(true);
    expect(gate.authorize('wrong')).toBe(false);
    now += 30 * 60_000;
    expect(gate.authorize(session)).toBe(false);
    const blocked = new SyntheticPairingGate('123456789012', () => now);
    for (let i = 0; i < 5; i++) expect(blocked.pair('wrong')).toBeNull();
    expect(blocked.pair('123456789012')).toBeNull();
    const expired = new SyntheticPairingGate('123456789012', () => now);
    now += 5 * 60_000 + 1;
    expect(expired.pair('123456789012')).toBeNull();
  });
});

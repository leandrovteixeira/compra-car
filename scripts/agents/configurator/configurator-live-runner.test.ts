import { describe, expect, it, vi } from 'vitest';
import { CONFIGURATOR_LIVE_SOURCES, runConfiguredConfiguratorPilot } from './configurator-live-runner';

describe('live configurator fail-closed execution gate', () => {
  it('blocks official Jeep source before launching any browser', async () => {
    const launch = vi.fn();
    await expect(runConfiguredConfiguratorPilot('jeepCompass', { launch }))
      .rejects.toThrow('CONFIGURATOR_AUTOMATION_NOT_AUTHORIZED');
    expect(launch).not.toHaveBeenCalled();
  });
  it('blocks Peugeot as a separate source with unresolved MY', async () => {
    const launch = vi.fn();
    await expect(runConfiguredConfiguratorPilot('peugeot208', { launch }))
      .rejects.toThrow('CONFIGURATOR_AUTOMATION_NOT_AUTHORIZED');
    expect(launch).not.toHaveBeenCalled();
    expect(CONFIGURATOR_LIVE_SOURCES.peugeot208.expectedModelYear).toBeNull();
  });
});

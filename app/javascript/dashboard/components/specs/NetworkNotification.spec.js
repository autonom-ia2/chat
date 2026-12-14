import { mount } from '@vue/test-utils';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { nextTick } from 'vue';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import NetworkNotification from '../NetworkNotification.vue';

vi.mock('vue-router', () => ({
  useRoute: () => ({ name: 'inbox_conversation' }),
}));
vi.mock('vue-i18n', async original => ({
  ...(await original()),
  useI18n: () => ({ t: chave => chave.split('.').at(-1) }),
}));

const mostrado = async aviso => {
  await nextTick();
  return aviso.find('.fixed').element.style.display;
};

describe('NetworkNotification', () => {
  let aviso;

  beforeEach(() => {
    vi.useFakeTimers();
    // Aba em segundo plano: o navegador não desenha, e o quadro pedido não vem.
    vi.stubGlobal('requestAnimationFrame', () => 0);
    aviso = mount(NetworkNotification, {
      attachTo: document.body,
      global: {
        // A animação de verdade, e não a de mentira do test-utils.
        stubs: { transition: false, 'fluent-icon': true, Button: true },
        mocks: { $t: chave => chave },
      },
    });
  });

  afterEach(() => {
    aviso.unmount();
    vi.unstubAllGlobals();
    vi.useRealTimers();
  });

  it('some depois da volta, mesmo com a aba em segundo plano (#3397)', async () => {
    expect(await mostrado(aviso)).toBe('none');

    emitter.emit(BUS_EVENTS.WEBSOCKET_DISCONNECT);
    expect(await mostrado(aviso)).toBe('');
    expect(aviso.text()).toContain('OFFLINE');

    emitter.emit(BUS_EVENTS.WEBSOCKET_RECONNECT);
    await nextTick();
    expect(aviso.text()).toContain('RECONNECTING');

    emitter.emit(BUS_EVENTS.WEBSOCKET_RECONNECT_COMPLETED);
    expect(await mostrado(aviso)).toBe('');
    expect(aviso.text()).toContain('RECONNECT_SUCCESS');

    vi.advanceTimersByTime(2000);
    expect(await mostrado(aviso)).toBe('none');
  });
});

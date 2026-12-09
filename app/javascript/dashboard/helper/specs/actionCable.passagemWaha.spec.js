import { describe, it, beforeEach, expect, vi } from 'vitest';
import ActionCableConnector from '../actionCable';

// #3599: o aviso da passagem da ligação passa pelo filtro do conector (a conta aberta) antes de chegar à loja.
const { passagem } = vi.hoisted(() => ({ passagem: vi.fn() }));

vi.mock('dashboard/stores/ligacoesWaha', async importOriginal => ({
  ...(await importOriginal()),
  useLigacoesWahaStore: () => ({ passagem }),
}));

vi.mock('shared/helpers/mitt', () => ({ emitter: { emit: vi.fn() } }));

vi.mock('dashboard/composables/useImpersonation', () => ({
  useImpersonation: () => ({ isImpersonating: { value: false } }),
}));

global.chatwootConfig = { websocketURL: 'wss://test.chatwoot.com' };

// Como o servidor manda (Waha::Ligacoes::AvisoDaPassagem#para).
const aviso = extra => ({
  id: 7,
  call_id: 'C1',
  provider: 'waha',
  tipo: 'falando',
  colega: 'Bruno Lima',
  ...extra,
});

describe('voice_call.passagem pelo conector (#3599)', () => {
  let conector;

  beforeEach(() => {
    passagem.mockClear();
    const store = {
      dispatch: vi.fn(),
      getters: {
        getCurrentAccountId: 1,
        'accounts/isFeatureEnabledonAccount': vi.fn(() => true),
      },
    };
    conector = ActionCableConnector.init(store, 'test-token');
  });

  it.each(['falando', 'desfeita', 'passada', 'atendida', 'espera'])(
    'o aviso "%s" da conta aberta chega à loja',
    tipo => {
      const data = aviso({ tipo, account_id: 1 });

      conector.onReceived({ event: 'voice_call.passagem', data });

      expect(passagem).toHaveBeenCalledWith(data);
    }
  );

  it('sem a conta, ou de outra conta, o conector descarta', () => {
    conector.onReceived({ event: 'voice_call.passagem', data: aviso() });
    conector.onReceived({
      event: 'voice_call.passagem',
      data: aviso({ account_id: 2 }),
    });

    expect(passagem).not.toHaveBeenCalled();
  });
});

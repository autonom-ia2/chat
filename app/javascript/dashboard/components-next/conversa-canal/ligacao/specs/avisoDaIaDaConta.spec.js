// #3508 — o aviso do sino da chave da OpenAI abre a página da chave, com o passo a passo e o campo.
import { abrirAvisoDaIaDaConta } from '../avisoDaIaDaConta';

const aviso = {
  id: 11,
  primaryActorId: 3,
  primaryActorType: 'Integrations::Hook',
  primaryActor: { id: 3, appId: 'crm_kanban_ai' },
};
const meta = { value: { unreadCount: 4 } };

describe('abrirAvisoDaIaDaConta', () => {
  it('marca como lido e abre a página da chave para trocar', async () => {
    const store = { dispatch: vi.fn().mockResolvedValue() };
    const router = { push: vi.fn() };

    await abrirAvisoDaIaDaConta(aviso, { store, router, meta });

    expect(store.dispatch).toHaveBeenCalledWith('notifications/read', {
      id: 11,
      primaryActorId: 3,
      primaryActorType: 'Integrations::Hook',
      unreadCount: 4,
    });
    expect(router.push).toHaveBeenCalledWith({
      name: 'settings_applications_integration',
      params: { integration_id: 'crm_kanban_ai' },
      query: { chave: 'trocar' },
    });
  });

  it('abre a página mesmo quando marcar como lido falha', async () => {
    const store = { dispatch: vi.fn().mockRejectedValue(new Error('rede')) };
    const router = { push: vi.fn() };

    await abrirAvisoDaIaDaConta(aviso, { store, router, meta });

    expect(router.push).toHaveBeenCalled();
  });
});

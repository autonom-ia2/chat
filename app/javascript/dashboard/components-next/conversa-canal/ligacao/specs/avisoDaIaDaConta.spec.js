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

  it('o aviso da ligação que a agente não atendeu (#3530) abre a página da agente, onde está o botão que resolve', async () => {
    const store = { dispatch: vi.fn().mockResolvedValue() };
    const router = { push: vi.fn() };
    const abrir = vi.spyOn(window, 'open').mockImplementation(() => null);

    await abrirAvisoDaIaDaConta(
      {
        ...aviso,
        meta: { estado: 'sem_credito', origem: 'ligacao', agente_id: 7 },
      },
      { store, router, meta }
    );

    expect(abrir).not.toHaveBeenCalled();
    expect(store.dispatch).toHaveBeenCalledWith(
      'notifications/read',
      expect.objectContaining({ id: 11 })
    );
    expect(router.push).toHaveBeenCalledWith({
      name: 'autonomia_agent_panel',
      params: { agentId: 7 },
    });
    abrir.mockRestore();
  });

  it('sem crédito abre a cobrança da OpenAI, não a troca da chave', async () => {
    const store = { dispatch: vi.fn().mockResolvedValue() };
    const router = { push: vi.fn() };
    const abrir = vi.spyOn(window, 'open').mockImplementation(() => null);

    await abrirAvisoDaIaDaConta(
      { ...aviso, meta: { estado: 'sem_credito' } },
      { store, router, meta }
    );

    expect(abrir).toHaveBeenCalledWith(
      expect.stringContaining('openai.com'),
      '_blank',
      'noopener'
    );
    expect(router.push).not.toHaveBeenCalled();
    abrir.mockRestore();
  });

  it('sem crédito abre a cobrança no mesmo passo do toque, antes de marcar como lido', () => {
    // O Safari do iPhone bloqueia janela aberta depois de um await.
    let terminarDeMarcar;
    const store = {
      dispatch: vi.fn(
        () =>
          new Promise(resolve => {
            terminarDeMarcar = resolve;
          })
      ),
    };
    const router = { push: vi.fn() };
    const abrir = vi.spyOn(window, 'open').mockImplementation(() => null);

    const aberto = abrirAvisoDaIaDaConta(
      { ...aviso, meta: { estado: 'sem_credito' } },
      { store, router, meta }
    );

    expect(abrir).toHaveBeenCalledTimes(1);
    expect(store.dispatch).toHaveBeenCalledWith(
      'notifications/read',
      expect.objectContaining({ id: 11 })
    );
    terminarDeMarcar();
    abrir.mockRestore();
    return aberto;
  });

  it('abre a página mesmo quando marcar como lido falha', async () => {
    const store = { dispatch: vi.fn().mockRejectedValue(new Error('rede')) };
    const router = { push: vi.fn() };

    await abrirAvisoDaIaDaConta(aviso, { store, router, meta });

    expect(router.push).toHaveBeenCalled();
  });
});

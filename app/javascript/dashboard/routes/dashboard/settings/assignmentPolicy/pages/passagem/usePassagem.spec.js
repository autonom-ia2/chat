import CrmKanbanAPI from 'dashboard/api/crmKanban';
import { usePassagem } from './usePassagem';
import { ETAPA_DESLIGADA, ETAPA_IGUAL, ETAPA_PROPRIA } from './passagem';

vi.mock('dashboard/api/crmKanban', () => ({
  default: {
    getAiSettings: vi.fn(),
    getPipelines: vi.fn(),
    updateAiSettings: vi.fn(),
  },
}));

const HANDOFF = {
  enabled: true,
  mode: 'round_robin',
  handoff_mode: 'r2_direct',
  trigger: '',
  prefer_online: true,
  pickup_threshold_seconds: 900,
  escalation_user_id: null,
  pool_type: 'inbox',
  pool_id: null,
  escalation_action: 'renotify',
};
const ajustes = {
  enabled: true,
  handoff: HANDOFF,
  inboxes: [{ id: 3, name: 'Site' }],
  team: [{ id: 7, name: 'Ana Ribeiro' }],
  stages: [
    { id: 1, name: 'Novo', handoff_custom: false, handoff: HANDOFF },
    {
      id: 2,
      name: 'Proposta',
      handoff_custom: true,
      handoff: { ...HANDOFF, handoff_mode: 'r3_invite' },
    },
    {
      id: 3,
      name: 'Fechado',
      handoff_custom: true,
      handoff: { ...HANDOFF, enabled: false },
    },
  ],
};

const resposta = payload => Promise.resolve({ data: { payload } });

describe('usePassagem', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmKanbanAPI.getAiSettings.mockImplementation(() => resposta(ajustes));
    CrmKanbanAPI.getPipelines.mockImplementation(() =>
      resposta([{ id: 9, name: 'Vendas' }])
    );
    CrmKanbanAPI.updateAiSettings.mockImplementation(() => resposta({}));
  });

  it('lê caixas, equipe e etapas só do ai_settings', async () => {
    // Arrange
    const passagem = usePassagem();

    // Act
    await passagem.carregar(9);

    // Assert
    expect(passagem.falhou.value).toBe(false);
    expect(passagem.caixas.value).toEqual([{ id: 3, name: 'Site' }]);
    expect(passagem.equipe.value).toEqual([{ id: 7, name: 'Ana Ribeiro' }]);
    expect(passagem.etapas.value.map(etapa => etapa.modo)).toEqual([
      ETAPA_IGUAL,
      ETAPA_PROPRIA,
      ETAPA_DESLIGADA,
    ]);
  });

  it('salva a regra do funil e a de cada etapa no formato do SettingsUpdater', async () => {
    // Arrange
    const passagem = usePassagem();
    await passagem.carregar(9);

    // Act
    const deuCerto = await passagem.salvar(9);

    // Assert
    expect(deuCerto).toBe(true);
    const [funil, corpo] = CrmKanbanAPI.updateAiSettings.mock.calls[0];
    expect(funil).toBe(9);
    expect(corpo.ai_settings.handoff).toMatchObject({
      enabled: true,
      handoff_mode: 'r2_direct',
    });
    expect(corpo.stage_handoff[1]).toEqual({ custom: false });
    expect(corpo.stage_handoff[2]).toMatchObject({
      custom: true,
      enabled: true,
      handoff_mode: 'r3_invite',
    });
    expect(corpo.stage_handoff[3]).toMatchObject({
      custom: true,
      enabled: false,
    });
    expect(passagem.alterado.value).toBe(false);
  });

  it('descarta a resposta de um funil antigo quando outro já foi pedido', async () => {
    // Arrange
    let soltarAntigo;
    CrmKanbanAPI.getAiSettings.mockImplementationOnce(
      () =>
        new Promise(soltar => {
          soltarAntigo = () =>
            soltar({ data: { payload: { ...ajustes, team: [] } } });
        })
    );
    const passagem = usePassagem();

    // Act
    const antigo = passagem.carregar(8);
    await passagem.carregar(9);
    soltarAntigo();
    await antigo;

    // Assert
    expect(passagem.equipe.value).toEqual([{ id: 7, name: 'Ana Ribeiro' }]);
    expect(passagem.carregando.value).toBe(false);
  });

  // #1593: "A mesma pessoa" num agente de IA. No servidor é pool_type 'ai_agent' + o id do agente; na tela, "ia:<id>".
  it('lê e salva o agente de IA em "A mesma pessoa", no funil e numa etapa', async () => {
    // Arrange
    const comIa = { ...HANDOFF, pool_type: 'ai_agent', pool_id: 4 };
    const lia = { id: 4, name: 'Lia', parado: false, caixas: [] };
    CrmKanbanAPI.getAiSettings.mockImplementation(() =>
      resposta({
        ...ajustes,
        handoff: comIa,
        ai_agents: [lia],
        stages: [{ id: 1, name: 'Novo', handoff_custom: true, handoff: comIa }],
      })
    );
    const passagem = usePassagem();

    // Act
    await passagem.carregar(9);
    await passagem.salvar(9);

    // Assert
    expect(passagem.agentesIa.value).toEqual([lia]);
    expect(passagem.regra.value).toMatchObject({
      pool_type: 'user',
      pool_id: 'ia:4',
    });
    const [, corpo] = CrmKanbanAPI.updateAiSettings.mock.calls[0];
    expect(corpo.ai_settings.handoff).toMatchObject({
      pool_type: 'ai_agent',
      pool_id: 4,
    });
    expect(corpo.stage_handoff[1]).toMatchObject({
      pool_type: 'ai_agent',
      pool_id: 4,
    });
  });

  // Pega: voltar para "Alguém da equipe" com a Lia escolhida antes salvava "A mesma pessoa = Lia".
  it('"Alguém da equipe" depois de escolher a Lia: salva a equipe, sem o agente', async () => {
    // Arrange
    const passagem = usePassagem();
    await passagem.carregar(9);
    passagem.regra.value = {
      ...passagem.regra.value,
      pool_type: 'inbox',
      pool_id: 'ia:4',
    };

    // Act
    await passagem.salvar(9);

    // Assert
    const [, corpo] = CrmKanbanAPI.updateAiSettings.mock.calls[0];
    expect(corpo.ai_settings.handoff).toMatchObject({
      pool_type: 'inbox',
      pool_id: null,
    });
  });

  it('sem a Fase 2 o servidor não manda agentes: a lista fica vazia', async () => {
    // Arrange
    const passagem = usePassagem();

    // Act
    await passagem.carregar(9);

    // Assert
    expect(passagem.agentesIa.value).toEqual([]);
  });

  it('se o servidor recusar, avisa que não salvou', async () => {
    // Arrange
    const passagem = usePassagem();
    await passagem.carregar(9);
    CrmKanbanAPI.updateAiSettings.mockImplementationOnce(() =>
      Promise.reject(new Error('422'))
    );

    // Act
    const deuCerto = await passagem.salvar(9);

    // Assert
    expect(deuCerto).toBe(false);
    expect(passagem.salvando.value).toBe(false);
  });

  // #4255 — quem vem da conferência de um canal: a regra não chama ninguém com a IA do funil desligada.
  describe('com a IA do funil desligada', () => {
    const salvarCom = async (opcoes, extra = {}) => {
      CrmKanbanAPI.getAiSettings.mockImplementation(() =>
        resposta({ ...ajustes, enabled: false, ...extra })
      );
      const passagem = usePassagem(opcoes);
      await passagem.carregar(9);
      await passagem.salvar(9);
      return {
        passagem,
        ia: CrmKanbanAPI.updateAiSettings.mock.calls[0][1].ai_settings,
      };
    };

    it('vindo do canal, ligar a regra liga a IA junto, sem escrever ao cliente', async () => {
      const { passagem, ia } = await salvarCom({ ligaIaJunto: true });

      expect(ia).toMatchObject({ enabled: true, callback_mode: 'reminder' });
      expect(passagem.iaDoFunilLigada.value).toBe(true);
    });

    it('não liga a IA quando nada chama a equipe, com automação de etapa ou fora do canal', async () => {
      const nada = {
        handoff: { ...HANDOFF, enabled: false },
        stages: [ajustes.stages[0]],
      };
      expect(
        (await salvarCom({ ligaIaJunto: true }, nada)).ia
      ).not.toHaveProperty('enabled');
      CrmKanbanAPI.updateAiSettings.mockClear();
      expect(
        (await salvarCom({ ligaIaJunto: true }, { automacao_ligada: true })).ia
      ).not.toHaveProperty('enabled');
      CrmKanbanAPI.updateAiSettings.mockClear();
      expect((await salvarCom()).ia).not.toHaveProperty('enabled');
    });
  });
});

import { shallowMount, flushPromises } from '@vue/test-utils';
import { createStore } from 'vuex';
import WhatsappHybridAPI from 'dashboard/api/whatsappHybrid';
import InboxHealthAPI from 'dashboard/api/inboxHealth';
import Settings from '../Settings.vue';
import { PARTES } from '../canal/partesDoCanal';

vi.mock('dashboard/api/whatsappHybrid', () => ({
  default: { show: vi.fn().mockResolvedValue({ data: {} }) },
}));
vi.mock('dashboard/api/inboxHealth', () => ({
  default: { getHealthStatus: vi.fn().mockResolvedValue({ data: {} }) },
}));

// Caixa de site: a aba de configurações mostra os quatro campos de escolha (Central de Ajuda, posição e tipo do
// balão, tempo de resposta).
const webWidgetInbox = {
  id: 7,
  name: 'Site',
  channel_type: 'Channel::WebWidget',
  reply_time: 'in_a_few_minutes',
  selected_feature_flags: [],
};

const mountSettings = ({
  horarioUnico = false,
  tab,
  porCaixa = false,
  robos = false,
} = {}) => {
  const store = createStore({
    getters: {
      getCurrentAccountId: () => 1,
      'accounts/getAccount': () => () => ({
        id: 1,
        autonomia_agente_ia_por_caixa: porCaixa,
      }),
      getCurrentUser: () => ({ id: 1, accounts: [] }),
      getCurrentCustomRoleId: () => null,
      'accounts/isFeatureEnabledonAccount': () => (_conta, flag) =>
        (horarioUnico && flag === 'horario_unico_caixa') ||
        (robos && flag === 'agent_bots'),
      'globalConfig/isOnChatwootCloud': () => false,
      'globalConfig/isMetaMessageSendingDisabled': () => false,
      'inboxes/getUIFlags': () => ({ isFetching: false }),
      'portals/allPortals': () => [],
      'inboxes/getInbox': () => () => webWidgetInbox,
      'inboxes/getInboxes': () => [webWidgetInbox],
      'inboxes/getInstagramInboxByInstagramId': () => () => null,
    },
    actions: {},
  });
  store.dispatch = vi.fn();
  return shallowMount(Settings, {
    global: {
      plugins: [store],
      renderStubDefaultSlot: true,
      mocks: {
        $t: key => key,
        $route: { params: { inboxId: '7', tab }, query: {}, name: 'x' },
        $router: { replace: vi.fn(), push: vi.fn() },
      },
    },
  });
};

const computeWhatsappUnauthorized = context =>
  Settings.computed.whatsappUnauthorized.call(context);

describe('Inbox Settings', () => {
  // #3669 (auditoria A27): com a tela nova, aba sem parte some sem aviso (partesDoCanal descarta chave desconhecida).
  // Todo sinal vale "sim" aqui (Proxy), então aparece toda aba que o Settings.vue sabe montar, inclusive uma nova atrás de
  // um sinal novo; cada uma precisa morar numa parte. Aba nova só atrás de um "não" (!sinal) escaparia: ponha no mapa.
  it('every tab the settings page can show has a part in the new channel screen', () => {
    const tudoSim = base =>
      new Proxy(base, {
        get: (alvo, chave) => (chave in alvo ? alvo[chave] : true),
      });
    const contexto = tudoSim({
      $t: chave => chave,
      accountId: 1,
      isFeatureEnabledonAccount: () => true,
      // #3748: sem o campo, o servidor não disse se é coexistência; as duas abas (Depois de 24 horas e Ligações) contam.
      inbox: tudoSim({
        medium: 'sms',
        phone_number: '+5511900000001',
        coexistencia: undefined,
      }),
    });
    const chaves = Settings.computed.tabs.call(contexto).map(aba => aba.key);
    const noMapa = new Set(PARTES.flatMap(parte => parte.abas));

    expect(chaves.length).toBeGreaterThanOrEqual(14);
    expect(chaves.filter(chave => !noMapa.has(chave))).toEqual([]);
  });

  // #3763: o servidor passou a responder a quem só vê. No desenho novo ela tem a parte travada; a aba antiga só tem
  // botões de mudar, e continua fora para ela.
  it.each([
    [true, false, true],
    [false, true, true],
    [false, false, false],
  ])(
    'WhatsApp API tab with new screen %s and inbox_manage %s',
    (canalConectadoNovo, podeConectar, tem) => {
      const contexto = {
        $t: chave => chave,
        isFeatureEnabledonAccount: () => false,
        hybridAvailable: true,
        canalConectadoNovo,
        podeConectar,
        leCelular24h: Settings.computed.leCelular24h.call({
          canalConectadoNovo,
          podeConectar,
        }),
        inbox: { channel_type: 'Channel::Whatsapp', coexistencia: true },
      };
      const chaves = Settings.computed.tabs.call(contexto).map(aba => aba.key);

      expect(chaves.includes('whatsapp-api')).toBe(tem);
    }
  );

  // #4012: a parte só existe no Instagram, com a flag dela e na tela nova do canal.
  it.each([
    [true, true, true, true],
    [false, true, true, false],
    [true, false, true, false],
    [true, true, false, false],
  ])(
    'Trazer conversas with new screen %s, Instagram %s and flag %s',
    (canalConectadoNovo, isAnInstagramChannel, flag, tem) => {
      expect(
        Settings.computed.temPortasDeEntrada.call({
          canalConectadoNovo,
          isAnInstagramChannel,
          accountId: 1,
          isFeatureEnabledonAccount: (_conta, nome) =>
            flag && nome === 'instagram_portas_de_entrada',
        })
      ).toBe(tem);
    }
  );

  // #4012: o login caiu com a parte aberta: o cartão do topo diz o que segue funcionando; quem não pode entrar lê a quem
  // pedir, sem botão.
  it.each([
    [true, 'TITULO', 'INSTAGRAM_PORTAS.LOGIN.BOTAO'],
    [false, 'TITULO_SO_VER', ''],
  ])(
    'login card in Trazer conversas with permission %s',
    (podeEntrarNoCanal, titulo, rotulo) => {
      const aviso = Settings.computed.avisoDoTopo.call({
        $t: chave => chave,
        canalConectadoNovo: true,
        parteAtual: 'trazer-conversas',
        estadoDoCanal: 'pede_login',
        podeEntrarNoCanal,
      });

      expect(aviso.titulo).toBe(`INSTAGRAM_PORTAS.LOGIN.${titulo}`);
      expect(aviso.rotulo).toBe(rotulo);
      expect(aviso.semPermissao).toBe(!podeEntrarNoCanal);
    }
  );

  // #3763: o celular caiu ou é de outro número. Quem só vê não ganha o botão de conectar: lê a quem pedir.
  it.each([
    ['CAIU', { status: 'disconnected' }],
    ['OUTRO', { connected: true, same_number: false }],
  ])(
    'top card for %s asks the admin when the person only sees',
    (chave, dados) => {
      const contexto = {
        $t: c => c,
        canalConectadoNovo: true,
        mostraParte24h: true,
        celular24h: dados,
      };
      const dono = Settings.computed.avisoDoCelular24h.call({
        ...contexto,
        podeConectar: true,
      });
      const soVe = Settings.computed.avisoDoCelular24h.call({
        ...contexto,
        podeConectar: false,
      });

      expect(dono.rotulo).toBe(`CANAL_24H.TOPO.${chave}_BOTAO`);
      expect(dono.semPermissao).toBe(false);
      expect(soVe.rotulo).toBe('');
      expect(soVe.semPermissao).toBe(true);
      expect(soVe.texto).toBe(
        chave === 'CAIU'
          ? 'CANAL_24H.TOPO.CAIU_TEXTO_SO_VER'
          : 'CANAL_24H.TOPO.OUTRO_TEXTO'
      );
    }
  );

  // #3763: na tela antiga, quem só vê não tem a aba; a consulta ao motor não sai.
  it.each([
    [false, false, 0],
    [true, false, 1],
    [false, true, 1],
  ])(
    'asks the engine with new screen %s and inbox_manage %s',
    async (canalConectadoNovo, podeConectar, vezes) => {
      WhatsappHybridAPI.show.mockClear();
      await Settings.methods.checkHybridAvailability.call({
        isAWhatsAppCloudChannel: true,
        leCelular24h: Settings.computed.leCelular24h.call({
          canalConectadoNovo,
          podeConectar,
        }),
        inbox: { id: 4 },
        $route: { params: {} },
      });

      expect(WhatsappHybridAPI.show).toHaveBeenCalledTimes(vezes);
    }
  );

  // #3763: dentro da parte, quem só vê não recebe o cartão do topo (a parte já diz); o selo segue com o alerta.
  it('hides the 24h top card inside the part only for who only sees', () => {
    const aviso = { estado: 'com_alerta', aba: 'depois-de-24-horas' };
    const contexto = {
      avisoDoTopo: aviso,
      estadoNoTopo: 'com_alerta',
      ehVisaoGeral: false,
      parteAtual: 'depois-de-24-horas',
    };
    const noTopo = extra =>
      Settings.computed.avisoNoTopo.call({ ...contexto, ...extra });

    expect(noTopo({ soPodeVer: true })).toBeNull();
    expect(noTopo({ soPodeVer: false })).toBe(aviso);
    expect(noTopo({ soPodeVer: true, parteAtual: 'mais-ajustes' })).toBe(aviso);
  });

  // #3669: a parte refeita (Quem atende) tem componente próprio; as abas de antes só voltam sem a flag.
  it('hides the old tabs of a redone part, and keeps them without the flag', () => {
    const partesDoCanal = [
      {
        chave: 'quem-atende',
        abas: ['collaborators', 'bot-configuration'],
        refeita: true,
      },
      { chave: 'horario', abas: ['business-hours', 'csat'] },
    ];
    const mostra = (contexto, chave) =>
      Settings.methods.mostraAba.call(
        { partesDoCanal, parteAtual: 'quem-atende', ...contexto },
        chave
      );

    expect(mostra({ canalConectadoNovo: true }, 'collaborators')).toBe(false);
    expect(mostra({ canalConectadoNovo: true }, 'bot-configuration')).toBe(
      false
    );
    expect(
      mostra({ canalConectadoNovo: true, parteAtual: 'horario' }, 'csat')
    ).toBe(true);
    expect(
      mostra(
        { canalConectadoNovo: false, selectedTabKey: 'collaborators' },
        'collaborators'
      )
    ).toBe(true);
  });

  it('shows WhatsApp reauthorization for embedded signup inboxes without checking account feature flags', () => {
    const isFeatureEnabledonAccount = vi.fn(() => false);

    const result = computeWhatsappUnauthorized({
      accountId: 1,
      isAWhatsAppCloudChannel: true,
      isEmbeddedSignupWhatsApp: true,
      isFeatureEnabledonAccount,
      isOnChatwootCloud: true,
      inbox: {
        reauthorization_required: true,
      },
    });

    expect(result).toBe(true);
    expect(isFeatureEnabledonAccount).not.toHaveBeenCalled();
  });

  // #3669 (C1): quem tem integration_manage sem ser administrador não recebe o provider_config; o pedido de login do
  // servidor (só para canal conectado pelo Facebook) basta para mostrar o botão de entrar de novo.
  it.each([
    [
      'admin, embedded signup',
      { provider_config: { source: 'embedded_signup' } },
      true,
    ],
    [
      'admin, manual',
      { provider_config: { source: 'manual' }, reauthorization_required: true },
      false,
    ],
    [
      'integration_manage, login asked',
      { reauthorization_required: true },
      true,
    ],
    [
      'integration_manage, nothing asked',
      { reauthorization_required: false },
      false,
    ],
    [
      'integration_manage, with the stored IDs',
      {
        reauthorization_ids: { business_account_id: 'w', phone_number_id: 'p' },
        reauthorization_required: false,
      },
      true,
    ],
  ])('embedded signup is known for %s', (_caso, inbox, esperado) => {
    expect(Settings.computed.isEmbeddedSignupWhatsApp.call({ inbox })).toBe(
      esperado
    );
  });

  // #3669 (A1): com a saúde da conta mostrando problema logo abaixo, o topo não fica verde.
  it.each([
    [
      'official, health did not open',
      { isAWhatsAppCloudChannel: true, healthError: { type: 'generic' } },
      true,
    ],
    [
      'official, webhook elsewhere',
      {
        isAWhatsAppCloudChannel: true,
        healthData: {
          webhook_configuration: { application: 'https://outro' },
          expected_webhook_url: 'https://certo',
        },
      },
      true,
    ],
    [
      'official, webhook right',
      {
        isAWhatsAppCloudChannel: true,
        healthData: {
          webhook_configuration: { phone_number: 'https://certo' },
          expected_webhook_url: 'https://certo',
        },
      },
      false,
    ],
    [
      'official, Meta sent no webhook',
      {
        isAWhatsAppCloudChannel: true,
        healthData: {
          webhook_configuration: null,
          expected_webhook_url: 'https://certo',
        },
      },
      true,
    ],
    [
      'official, health still loading',
      { isAWhatsAppCloudChannel: true },
      false,
    ],
    [
      'official, number restricted',
      { isAWhatsAppCloudChannel: true, healthData: { status: 'RESTRICTED' } },
      true,
    ],
    // A qualidade baixa tem o cartão próprio da Meta (avisoDoTopo), com o que fazer; não é o aviso genérico.
    [
      'official, quality red',
      { isAWhatsAppCloudChannel: true, healthData: { quality_rating: 'RED' } },
      false,
    ],
    [
      'twilio, unhealthy',
      { shouldShowTwilioHealth: true, healthData: { status: 'unhealthy' } },
      true,
    ],
    [
      'twilio, healthy',
      { shouldShowTwilioHealth: true, healthData: { status: 'healthy' } },
      false,
    ],
    ['site, nothing to read', { healthError: { type: 'generic' } }, false],
  ])('account health problem for %s', (_caso, contexto, esperado) => {
    expect(Settings.computed.saudeComProblema.call(contexto)).toBe(esperado);
  });

  it('the top never says working while the account health shows a problem', () => {
    const topo = contexto =>
      Settings.computed.estadoNoTopo.call({
        canalConectadoNovo: true,
        ...contexto,
      });
    expect(topo({ estadoDoCanal: 'funcionando', saudeComProblema: true })).toBe(
      'ver_saude'
    );
    expect(topo({ estadoDoCanal: 'pede_login', saudeComProblema: true })).toBe(
      'pede_login'
    );
    expect(
      topo({ estadoDoCanal: 'funcionando', saudeComProblema: false })
    ).toBe('funcionando');
    expect(
      topo({
        estadoDoCanal: 'funcionando',
        saudeSemResposta: true,
        saudeComProblema: true,
      })
    ).toBe('saude_sem_resposta');
    // Primeira carga do oficial: a saúde ainda não respondeu; nada de "Funcionando".
    expect(
      topo({
        estadoDoCanal: 'funcionando',
        isAWhatsAppCloudChannel: true,
        healthData: null,
      })
    ).toBe('conferindo_saude');
    expect(
      topo({
        estadoDoCanal: 'funcionando',
        isAWhatsAppCloudChannel: true,
        healthData: { status: 'CONNECTED' },
      })
    ).toBe('funcionando');
  });

  // 1c + 1b: a Meta pedindo login vem antes de tudo; um problema na saúde vem antes do aviso de qualidade, e o cartão do
  // aviso só aparece quando é ele que o topo mostra.
  it('orders the Meta notices with the account health on the top', () => {
    const qualidade = { estado: 'qualidade_baixa' };
    const base = {
      canalConectadoNovo: true,
      estadoDoCanal: 'funcionando',
      isAWhatsAppCloudChannel: true,
      healthData: { quality_rating: 'RED' },
    };
    const topo = contexto =>
      Settings.computed.estadoNoTopo.call({ ...base, ...contexto });
    expect(topo({ avisoDoTopo: qualidade })).toBe('qualidade_baixa');
    expect(topo({ avisoDoTopo: qualidade, saudeComProblema: true })).toBe(
      'ver_saude'
    );
    expect(
      topo({ avisoDoTopo: { estado: 'pede_login' }, saudeSemResposta: true })
    ).toBe('pede_login');
    // O cadastro por terminar conserta o número: o passo dele vem antes da saúde.
    expect(
      topo({
        avisoDoTopo: { estado: 'com_alerta', cadastro: true },
        saudeComProblema: true,
      })
    ).toBe('com_alerta');
    const cartao = estadoNoTopo =>
      Settings.computed.avisoNoTopo.call({
        avisoDoTopo: qualidade,
        estadoNoTopo,
      });
    expect(cartao('qualidade_baixa')).toBe(qualidade);
    expect(cartao('ver_saude')).toBe(null);
  });

  // #3669 (1c): cadastro por terminar (B6) e Instagram restrito pela Meta (A5) viram o cartão do topo, com um passo.
  it('turns the unfinished registration and the Meta restriction into top notices', () => {
    const aviso = contexto =>
      Settings.computed.avisoDoTopo.call({
        canalConectadoNovo: true,
        estadoDoCanal: 'funcionando',
        canManageIntegrations: true,
        $t: chave => chave,
        ...contexto,
      });
    expect(
      aviso({
        isAWhatsAppCloudChannel: true,
        whatsappRegistrationIncomplete: true,
      })
    ).toMatchObject({
      estado: 'com_alerta',
      acao: 'entrar',
      semPermissao: false,
    });
    expect(
      aviso({
        isAWhatsAppCloudChannel: true,
        whatsappRegistrationIncomplete: true,
        canManageIntegrations: false,
      })
    ).toMatchObject({ rotulo: '', semPermissao: true });
    expect(
      aviso({
        showInstagramRestrictionSettingsBanner: true,
        metaRestrictionStatusUrl: 'https://status.exemplo.test',
      })
    ).toMatchObject({
      estado: 'com_alerta',
      acao: 'link',
      link: 'https://status.exemplo.test',
    });
  });

  // #3669 (A9): o e-mail comum não afirma que funciona; diz como conferir.
  it('gives a plain email inbox a neutral way to check, with the next step', () => {
    const frase = contexto =>
      Settings.computed.fraseNeutra.call({
        isAnEmailChannel: true,
        inbox: { email: 'contato@exemplo.test', imap_enabled: true },
        $t: (chave, valores) => (valores ? `${chave} ${valores.email}` : chave),
        destinoDaParte: aba => ({ name: aba }),
        ...contexto,
      });
    expect(frase()).toEqual({
      texto:
        'CANAIS_DE_ATENDIMENTO.CANAL.VISAO.EMAIL_NEUTRO.SENHA contato@exemplo.test',
      rotulo: 'CANAIS_DE_ATENDIMENTO.CANAL.VISAO.EMAIL_NEUTRO.BOTAO_SENHA',
      para: { name: 'configuration', hash: '#codigo-do-canal' },
    });
    expect(frase({ inbox: { email: 'contato@exemplo.test' } }).rotulo).toBe(
      'CANAIS_DE_ATENDIMENTO.CANAL.VISAO.EMAIL_NEUTRO.BOTAO_ENCAMINHAMENTO'
    );
    expect(frase({ isAGoogleInbox: true })).toBe(null);
    expect(frase({ isAnEmailChannel: false })).toBe(null);
  });

  // Diretor de arte (1c, rodada 4): número limitado e recebimento perdido trazem o passo no topo, não no corpo.
  it('puts the Meta number and webhook steps on the top card', () => {
    const aviso = contexto =>
      Settings.computed.avisoDoTopo.call({
        canalConectadoNovo: true,
        estadoDoCanal: 'funcionando',
        isAWhatsAppCloudChannel: true,
        podeConectar: true,
        $t: chave => chave,
        ...contexto,
      });
    expect(aviso({ vereditoDaMeta: 'webhook' })).toMatchObject({
      estado: 'ver_saude',
      acao: 'registrar',
      semPermissao: false,
    });
    expect(
      aviso({ vereditoDaMeta: 'webhook', podeConectar: false })
    ).toMatchObject({ rotulo: '', semPermissao: true });
    // Da segunda falha do "Registrar agora" em diante, o cartão traz o pedido ao suporte.
    expect(
      aviso({ vereditoDaMeta: 'webhook', falhasDoRegistro: 1 }).suporte
    ).toBe('');
    expect(
      aviso({ vereditoDaMeta: 'webhook', falhasDoRegistro: 2 }).suporte
    ).toBe('REGISTRO');
    // O erro fica no cartão: a primeira falha diz para tentar de novo, a segunda aponta o suporte.
    expect(aviso({ vereditoDaMeta: 'webhook', falhasDoRegistro: 0 }).erro).toBe(
      ''
    );
    expect(
      aviso({ vereditoDaMeta: 'webhook', falhasDoRegistro: 1 }).erro
    ).toContain('WEBHOOK.ERRO');
    expect(
      aviso({ vereditoDaMeta: 'webhook', falhasDoRegistro: 3 }).erro
    ).toContain('WEBHOOK.ERRO_DE_NOVO');
    expect(aviso({ vereditoDaMeta: 'numero' })).toMatchObject({
      estado: 'ver_saude',
      acao: 'link',
      link: 'https://business.facebook.com/wa/manage/home/',
    });
  });

  // Diretor de arte (1c, rodada 3): a falha que se repete leva à Ajuda; o contador zera quando o canal muda.
  it('counts the failed sign-ins and starts over when the channel changes', () => {
    const contexto = { erroDoLogin: '', falhasDoLogin: 0 };
    Settings.methods.loginFalhou.call(contexto, 'outro');
    Settings.methods.loginFalhou.call(contexto);
    expect(contexto).toEqual({ erroDoLogin: 'outro', falhasDoLogin: 2 });
    // Cancelar recomeça a conta: o próximo erro da plataforma é o primeiro.
    Settings.methods.loginFalhou.call(contexto, 'cancelou');
    expect(contexto.falhasDoLogin).toBe(0);
    Settings.watch.estadoDoCanal.call(contexto);
    expect(contexto).toEqual({ erroDoLogin: '', falhasDoLogin: 0 });
  });

  // Diretor de arte (1b): enquanto pergunta de novo, o erro fica; o topo não pisca verde.
  it('keeps the error while checking the account health again', async () => {
    let responder;
    InboxHealthAPI.getHealthStatus.mockReturnValueOnce(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    const contexto = {
      inbox: { id: 7 },
      isAWhatsAppCloudChannel: true,
      healthError: { type: 'generic' },
      falhasDaSaude: 1,
    };
    const pergunta = Settings.methods.fetchHealthData.call(contexto);
    expect(contexto.healthError).toEqual({ type: 'generic' });
    expect(contexto.isLoadingHealth).toBe(true);
    responder({ data: { status: 'CONNECTED' } });
    await pergunta;
    expect(contexto.healthError).toBe(null);
    expect(contexto.falhasDaSaude).toBe(0);
  });

  it('health that did not open asks to check again; access refused is a problem to see', () => {
    const sem = contexto =>
      Settings.computed.saudeSemResposta.call({
        isAWhatsAppCloudChannel: true,
        ...contexto,
      });
    expect(sem({ healthError: { type: 'generic' } })).toBe(true);
    expect(sem({ healthError: { type: 'authorization' } })).toBe(false);
    expect(sem({ healthError: null })).toBe(false);
  });

  // Codex (1b): salvar as credenciais da migração pede integration_manage; sem ela, o aviso não aparece.
  it('manual migration only for who can save credentials', () => {
    const migracao = canManageIntegrations =>
      Settings.computed.showWhatsAppManualMigration.call({
        isAWhatsAppCloudChannel: true,
        isEmbeddedSignupWhatsApp: true,
        canManageIntegrations,
        healthData: { is_on_biz_app: false },
        healthError: null,
        accountId: 1,
        isFeatureEnabledonAccount: () => true,
      });
    expect(migracao(true)).toBe(true);
    expect(migracao(false)).toBe(false);
  });

  it('does not show WhatsApp reauthorization for manual WhatsApp inboxes', () => {
    const result = computeWhatsappUnauthorized({
      isAWhatsAppCloudChannel: true,
      isEmbeddedSignupWhatsApp: false,
      inbox: {
        reauthorization_required: true,
      },
    });

    expect(result).toBe(false);
  });

  // #3388/#3407: só some quando o servidor diz que a caixa não tem o recurso ou que a pessoa não pode mexer nele. Qualquer
  // outro erro mantém a aba, que diz que não abriu e tenta de novo.
  it.each([
    [
      'engine unavailable',
      { status: 503, data: { error: 'engine_unavailable' } },
      true,
    ],
    ['server error', { status: 500, data: {} }, true],
    ['no answer at all', undefined, true],
    ['not available', { status: 404, data: { error: 'not_available' } }, false],
    ['not allowed', { status: 401, data: {} }, false],
  ])('WhatsApp API tab on %s', async (_caso, response, tem) => {
    WhatsappHybridAPI.show.mockRejectedValueOnce({ response });
    const context = {
      isAWhatsAppCloudChannel: true,
      leCelular24h: true,
      inbox: { id: 7 },
      $route: { params: {} },
    };
    await Settings.methods.checkHybridAvailability.call(context);

    expect(context.hybridAvailable).toBe(tem);
  });

  // #3748: o "Reconectar a caixa" da ligação leva direto à aba WhatsApp API, que só existe depois da resposta.
  it('opens the WhatsApp API tab of a direct link once the hybrid answers', async () => {
    WhatsappHybridAPI.show.mockResolvedValueOnce({ data: { available: true } });
    const setTabFromRouteParam = vi.fn();
    const context = {
      isAWhatsAppCloudChannel: true,
      leCelular24h: true,
      inbox: { id: 7 },
      $route: { params: { tab: 'whatsapp-api' } },
      setTabFromRouteParam,
    };
    await Settings.methods.checkHybridAvailability.call(context);

    expect(context.hybridAvailable).toBe(true);
    expect(setTabFromRouteParam).toHaveBeenCalled();
  });

  // #1487: escolha única pelo ChoiceSelect (teclado WAI-ARIA, 44 px), nunca pelo Select antigo.
  // #3687 e #3753 (A): a flag, o tipo e o canal chegam em qualquer ordem; o sinal do site só é buscado com os três.
  it('looks for the site signal only on a site chat with the new screen flag', () => {
    const canal = contexto =>
      Settings.computed.canalDoSinalDoSite.call({
        canalConectadoNovo: true,
        isAWebWidgetInbox: true,
        inbox: { id: 7 },
        ...contexto,
      });

    expect(canal()).toBe(7);
    expect(canal({ canalConectadoNovo: false })).toBeNull();
    expect(canal({ isAWebWidgetInbox: false })).toBeNull();
    expect(canal({ inbox: {} })).toBeNull();
  });

  it('uses ChoiceSelect for single choices, not the old Select', () => {
    expect(Settings.components.ChoiceSelect).toBeDefined();
    expect(Settings.components.SelectInput).toBeUndefined();
  });

  // #1487: nenhuma escolha da configuração da caixa renderiza <select> nativo.
  it('renders the inbox settings choices without any native select', async () => {
    const wrapper = mountSettings();
    await flushPromises();

    expect(
      wrapper.findAllComponents({ name: 'ChoiceSelect' }).length
    ).toBeGreaterThanOrEqual(4);
    expect(wrapper.find('select').exists()).toBe(false);
  });

  // #1619: com a flag horario_unico_caixa, a aba de horário mostra o horário do canal do fork.
  it.each([
    [false, 'WeeklyAvailability', 'HorarioDoCanal'],
    [true, 'HorarioDoCanal', 'WeeklyAvailability'],
  ])(
    'business hours tab with horario_unico_caixa=%s renders %s',
    async (horarioUnico, aparece, some) => {
      const wrapper = mountSettings({ horarioUnico, tab: 'business-hours' });
      await flushPromises();

      expect(wrapper.findComponent({ name: aparece }).exists()).toBe(true);
      expect(wrapper.findComponent({ name: some }).exists()).toBe(false);
    }
  );
  // #1648 — a aba "Agente de IA" por caixa só com a chave da conta; desligada, as abas da main.
  describe('AI agent tab per inbox', () => {
    const aba = (wrapper, chave) =>
      wrapper.vm.tabs.find(tab => tab.key === chave)?.name;
    const abrirAbaDoRobo = async wrapper => {
      wrapper.vm.selectedTabIndex = wrapper.vm.tabs.findIndex(
        tab => tab.key === 'bot-configuration'
      );
      await flushPromises();
    };

    it('off: the Bot tab with the original BotConfiguration and the Collaborators tab, as on main', async () => {
      const wrapper = mountSettings({ robos: true });
      await flushPromises();

      expect(aba(wrapper, 'bot-configuration')).toBe(
        'INBOX_MGMT.TABS.BOT_CONFIGURATION'
      );
      expect(aba(wrapper, 'collaborators')).toBe(
        'INBOX_MGMT.TABS.COLLABORATORS'
      );
      await abrirAbaDoRobo(wrapper);
      expect(wrapper.findComponent({ name: 'BotConfiguration' }).exists()).toBe(
        true
      );
      expect(wrapper.findComponent({ name: 'AbaAgenteDeIa' }).exists()).toBe(
        false
      );
    });

    it('on: the AI agent tab and the Users tab', async () => {
      const wrapper = mountSettings({ robos: true, porCaixa: true });
      await flushPromises();

      expect(aba(wrapper, 'bot-configuration')).toBe(
        'AGENTS.CAIXA_AGENTE_IA.ABA'
      );
      expect(aba(wrapper, 'collaborators')).toBe('AGENTS.CAIXA_USUARIOS.ABA');
      await abrirAbaDoRobo(wrapper);
      expect(wrapper.findComponent({ name: 'AbaAgenteDeIa' }).exists()).toBe(
        true
      );
    });
  });

  // #3325: a caixa do WhatsApp API não tem o campo do endereço na tela; salvar a tela não mexe nele.
  describe('webhook address on save', () => {
    const channelSaved = async ({ isWahaInbox, canManageIntegrations }) => {
      const dispatch = vi.fn();
      await Settings.methods.updateInbox.call({
        widgetBuilderStorageKey: 'key',
        currentInboxId: 7,
        inbox: {},
        portals: [],
        webhookUrl: 'https://example.com/hook',
        isWahaInbox,
        canManageIntegrations,
        $store: { dispatch },
        $t: key => key,
      });
      expect(dispatch).toHaveBeenCalledWith(
        'inboxes/updateInbox',
        expect.anything()
      );
      return dispatch.mock.calls[0][1].channel;
    };

    it('is not sent for a WhatsApp API inbox', async () => {
      const channel = await channelSaved({
        isWahaInbox: true,
        canManageIntegrations: true,
      });
      expect(channel).not.toHaveProperty('webhook_url');
    });

    it('is still sent for the other API inboxes, only by who manages integrations', async () => {
      const channel = await channelSaved({
        isWahaInbox: false,
        canManageIntegrations: true,
      });
      expect(channel.webhook_url).toBe('https://example.com/hook');

      const withoutKey = await channelSaved({
        isWahaInbox: false,
        canManageIntegrations: false,
      });
      expect(withoutKey).not.toHaveProperty('webhook_url');
    });
  });
});

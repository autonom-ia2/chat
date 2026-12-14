import { mount, flushPromises } from '@vue/test-utils';
import InboxesAPI from 'dashboard/api/inboxes';
import LigacoesDaMeta from '../LigacoesDaMeta.vue';

// #3669 (telas 20, 28 e 29): pedir as ligações à Meta, esperar a resposta e, se ela recusar, dizer o motivo e o caminho.
const dispatch = vi.fn(() => Promise.resolve());
vi.mock('vuex', () => ({ useStore: () => ({ dispatch }) }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/inboxes', () => ({
  default: {
    enableWhatsappCalling: vi.fn(),
    disableWhatsappCalling: vi.fn(),
    setInboundCalls: vi.fn(),
    setCallRecording: vi.fn(() => Promise.resolve({})),
    show: vi.fn(() => new Promise(() => {})),
  },
}));

const montar = (providerConfig = {}, inbox = {}) =>
  mount(LigacoesDaMeta, {
    props: { inbox: { id: 5, ...inbox, provider_config: providerConfig } },
    global: { stubs: { PedirAjudaAEquipe: true, TextArea: true } },
  });

describe('LigacoesDaMeta (#3669)', () => {
  beforeEach(() => vi.clearAllMocks());
  afterEach(() => vi.useRealTimers());

  it('desligadas: a frente diz o que acontece ao ligar, sem aviso à parte; o que vem depois da ligação não ocupa a tela', () => {
    const wrapper = montar();
    expect(wrapper.find('[data-frente-apoio]').text()).toBe(
      'CANAL_LIGACOES.RECEBER_AO_LIGAR'
    );
    expect(wrapper.find('[data-meta-info]').exists()).toBe(false);
    expect(wrapper.find('[data-chave-gravar]').exists()).toBe(false);
    expect(wrapper.find('[data-botao-ajustar]').exists()).toBe(false);
    expect(wrapper.find('[data-meta-permissao]').exists()).toBe(false);
  });

  it('pedindo: a chave fica travada e a tela diz que espera a Meta', async () => {
    let responder;
    InboxesAPI.enableWhatsappCalling.mockReturnValue(
      new Promise(r => {
        responder = r;
      })
    );
    const wrapper = montar();
    await wrapper.find('[data-chave-meta]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-meta-pedindo]').exists()).toBe(true);
    expect(wrapper.find('[data-chave-meta]').attributes('aria-disabled')).toBe(
      'true'
    );
    // a chave em espera dispensa a palavra (#3774)
    expect(
      wrapper.find('[data-chave-meta] [data-estado-da-chave]').exists()
    ).toBe(false);
    expect(wrapper.find('[data-chave-esperando]').exists()).toBe(true);
    // o aviso de pedindo já diz o que acontece: a linha de apoio sai
    expect(wrapper.find('[data-frente-apoio]').exists()).toBe(false);
    responder({});
    await flushPromises();
    expect(wrapper.find('[data-meta-pedindo]').exists()).toBe(false);
    expect(wrapper.find('[data-chave-esperando]').exists()).toBe(false);
  });

  it('a Meta recusou: não mostra o texto do servidor; dá "Pedir de novo" e a ajuda', async () => {
    InboxesAPI.enableWhatsappCalling.mockRejectedValue({
      response: {
        status: 422,
        data: { message: 'Número sem verificação da empresa' },
      },
    });
    const wrapper = montar();
    await wrapper.find('[data-chave-meta]').trigger('click');
    await flushPromises();
    const recusa = wrapper.find('[data-meta-recusou]');
    expect(recusa.exists()).toBe(true);
    expect(recusa.text()).not.toContain('Número sem verificação');
    expect(wrapper.find('[data-frente-apoio]').exists()).toBe(false);
    expect(wrapper.find('[data-pedir-de-novo]').exists()).toBe(true);
    expect(wrapper.findComponent({ name: 'PedirAjudaAEquipe' }).exists()).toBe(
      true
    );

    InboxesAPI.enableWhatsappCalling.mockResolvedValue({});
    await wrapper.find('[data-pedir-de-novo]').trigger('click');
    await flushPromises();
    expect(InboxesAPI.enableWhatsappCalling).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[data-meta-recusou]').exists()).toBe(false);
  });

  it('#3759: a porta fora do ar: o aviso diz que toca para a equipe e que a agente volta sozinha', () => {
    const fora = montar({ calling_enabled: true }, { porta_fora: 'Bia' });
    expect(fora.find('[data-porta-fora]').text()).toContain(
      'PORTA_FORA_TITULO'
    );
    // Sem agente que atenda a caixa (o servidor manda nil), com as ligações desligadas ou pausadas: sem aviso.
    const sem = [
      montar({ calling_enabled: true }),
      montar({}, { porta_fora: 'Bia' }),
      montar(
        { calling_enabled: true },
        { porta_fora: 'Bia', inbound_calls_enabled: false }
      ),
    ];
    sem.forEach(wrapper =>
      expect(wrapper.find('[data-porta-fora]').exists()).toBe(false)
    );
  });

  it('#3759: relê só a porta ao abrir e a cada minuto (o formulário fica), e para ao sair', async () => {
    vi.useFakeTimers();
    InboxesAPI.show.mockResolvedValue({ data: { porta_fora: 'Bia' } });
    const wrapper = montar({ calling_enabled: true });
    expect(InboxesAPI.show).toHaveBeenCalledWith(5);
    await flushPromises();
    expect(wrapper.find('[data-porta-fora]').exists()).toBe(true);
    expect(dispatch).not.toHaveBeenCalledWith('inboxes/getItem', 5);

    InboxesAPI.show.mockResolvedValue({ data: { porta_fora: null } });
    vi.advanceTimersByTime(60000);
    await flushPromises();
    expect(wrapper.find('[data-porta-fora]').exists()).toBe(false);

    wrapper.unmount();
    InboxesAPI.show.mockClear();
    vi.advanceTimersByTime(60000);
    expect(InboxesAPI.show).not.toHaveBeenCalled();
    InboxesAPI.show.mockImplementation(() => new Promise(() => {}));
  });

  it('ligadas: na frente o pronto; gravar e o pedido de permissão em Ajustar', async () => {
    const wrapper = montar({ calling_enabled: true });
    expect(wrapper.find('[data-frente-texto]').text()).toContain(
      'PRONTO_TITULO'
    );
    const ajustes = () => wrapper.find('[data-meta-ajustes]');
    expect(ajustes().attributes('style')).toContain('display: none');
    await wrapper.find('[data-botao-ajustar]').trigger('click');
    expect(ajustes().attributes('style') || '').not.toContain('display: none');
    expect(
      wrapper.find('[data-chave-gravar]').attributes('aria-disabled')
    ).toBeUndefined();
    expect(wrapper.find('[data-meta-permissao]').exists()).toBe(true);
  });

  it('a permissão salvando e a pessoa volta a escrever: o que escreveu depois fica no campo', async () => {
    let soltar;
    let wrapper;
    // Como na loja de verdade: a releitura da caixa traz o texto salvo, e o formulário é trocado.
    dispatch.mockImplementation(acao => {
      if (acao === 'inboxes/updateInbox')
        return new Promise(r => {
          soltar = r;
        });
      if (acao === 'inboxes/getItem')
        return wrapper.setProps({
          inbox: {
            id: 5,
            provider_config: {
              calling_enabled: true,
              call_permission_request_body: 'Podemos ligar?',
            },
          },
        });
      return Promise.resolve();
    });
    wrapper = montar({ calling_enabled: true });
    await wrapper.find('[data-botao-ajustar]').trigger('click');
    const campo = wrapper.findComponent({ name: 'TextArea' });
    campo.vm.$emit('update:modelValue', 'Podemos ligar?');
    campo.vm.$emit('blur');
    await flushPromises();
    campo.vm.$emit('update:modelValue', 'Podemos ligar agora?');
    soltar({});
    await flushPromises();
    expect(campo.props('modelValue')).toBe('Podemos ligar agora?');
    expect(wrapper.find('[data-meta-permissao-situacao]').text()).not.toContain(
      'SALVO.SALVO'
    );
    dispatch.mockImplementation(() => Promise.resolve());
  });

  it('pausadas: a frente diz que não tocam aqui e volta a tocar com um toque', async () => {
    InboxesAPI.setInboundCalls.mockResolvedValue({});
    const wrapper = montar(
      { calling_enabled: true },
      { inbound_calls_enabled: false }
    );
    expect(wrapper.find('[data-frente-texto]').text()).toContain(
      'PAUSADAS_ESTADO'
    );
    await wrapper.find('[data-voltar-a-tocar]').trigger('click');
    await flushPromises();
    expect(InboxesAPI.setInboundCalls).toHaveBeenCalledWith(5, true);
    expect(wrapper.find('[data-chave-chegam]').exists()).toBe(false);
    expect(wrapper.emitted('ativou')).toHaveLength(1);
  });

  // #3759: quem veio da linha "Ligações" de um agente volta para lá quando as ligações passam a atender.
  it('ligadas pela chave, com as que chegam ligadas: avisa que passaram a atender', async () => {
    InboxesAPI.enableWhatsappCalling.mockResolvedValue({});
    const wrapper = montar();
    await wrapper.find('[data-chave-meta]').trigger('click');
    await flushPromises();
    expect(wrapper.emitted('ativou')).toHaveLength(1);
  });

  // Codex, 12/12: o pedido de permissão que não salvou segura a pessoa na tela; a volta levaria o texto embora.
  it('voltar a tocar com o pedido de permissão sem salvar: não avisa', async () => {
    InboxesAPI.setInboundCalls.mockResolvedValue({});
    const wrapper = montar(
      { calling_enabled: true },
      { inbound_calls_enabled: false }
    );
    await wrapper.find('[data-botao-ajustar]').trigger('click');
    const campo = wrapper.findComponent({ name: 'TextArea' });
    campo.vm.$emit('update:modelValue', 'Podemos ligar agora?');
    await wrapper.find('[data-voltar-a-tocar]').trigger('click');
    await flushPromises();
    expect(InboxesAPI.setInboundCalls).toHaveBeenCalledWith(5, true);
    expect(wrapper.emitted('ativou')).toBeUndefined();
  });

  it('voltar a tocar e não salvar: não avisa', async () => {
    InboxesAPI.setInboundCalls.mockRejectedValue(new Error('falhou'));
    const wrapper = montar(
      { calling_enabled: true },
      { inbound_calls_enabled: false }
    );
    await wrapper.find('[data-voltar-a-tocar]').trigger('click');
    await flushPromises();
    expect(wrapper.emitted('ativou')).toBeUndefined();
  });

  it('desligar a de cima pergunta antes e oferece só pausar as que chegam', async () => {
    InboxesAPI.setInboundCalls.mockResolvedValue({});
    const wrapper = montar({ calling_enabled: true });
    await wrapper.find('[data-chave-meta]').trigger('click');
    expect(wrapper.find('[data-meta-confirmar-desligar]').exists()).toBe(true);
    expect(InboxesAPI.disableWhatsappCalling).not.toHaveBeenCalled();

    await wrapper.find('[data-so-pausar-meta]').trigger('click');
    await flushPromises();
    expect(InboxesAPI.setInboundCalls).toHaveBeenCalledWith(5, false);
    expect(InboxesAPI.disableWhatsappCalling).not.toHaveBeenCalled();
    expect(wrapper.find('[data-meta-confirmar-desligar]').exists()).toBe(false);
  });

  it('sem resposta da Meta: não culpa a Meta, diz que nada mudou e oferece pedir de novo', async () => {
    InboxesAPI.enableWhatsappCalling.mockRejectedValue(new Error('timeout'));
    const wrapper = montar();
    await wrapper.find('[data-chave-meta]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-meta-recusou]').exists()).toBe(false);
    const aviso = wrapper.find('[data-meta-nao-pediu]');
    expect(aviso.exists()).toBe(true);
    expect(wrapper.find('[data-pedir-de-novo]').exists()).toBe(true);
    // Sem beco sem saída: se pedir de novo também falhar, a equipe resolve.
    expect(
      aviso.findComponent({ name: 'PedirAjudaAEquipe' }).attributes('motivo')
    ).toBe('NAO_PEDIU');
  });

  it('ligar Gravar e falhar: mostra que não salvou e Tentar de novo, mesmo com Gravar voltando a desligada', async () => {
    InboxesAPI.setCallRecording.mockRejectedValueOnce(new Error('falhou'));
    const wrapper = mount(LigacoesDaMeta, {
      props: {
        inbox: {
          id: 5,
          recording_enabled: false,
          provider_config: { calling_enabled: true },
        },
      },
      global: { stubs: { PedirAjudaAEquipe: true, TextArea: true } },
    });
    await wrapper.find('[data-botao-ajustar]').trigger('click');
    await wrapper.find('[data-chave-gravar]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-meta-situacao]').exists()).toBe(true);
    expect(wrapper.find('[data-meta-depois]').text()).toContain(
      'ESCREVER_PRECISA_GRAVAR'
    );
    expect(wrapper.find('[data-meta-situacao]').text()).toContain('NAO_SALVOU');
  });

  it('escrever a permissão e tocar em Gravar logo em seguida: o toque não se perde, os dois salvam em fila', async () => {
    let soltarPermissao;
    dispatch.mockImplementation(acao =>
      acao === 'inboxes/updateInbox'
        ? new Promise(r => {
            soltarPermissao = r;
          })
        : Promise.resolve()
    );
    const wrapper = mount(LigacoesDaMeta, {
      props: {
        inbox: {
          id: 5,
          recording_enabled: false,
          provider_config: { calling_enabled: true },
        },
      },
      global: { stubs: { PedirAjudaAEquipe: true, TextArea: true } },
    });
    await wrapper.find('[data-botao-ajustar]').trigger('click');
    const campo = wrapper.findComponent({ name: 'TextArea' });
    campo.vm.$emit('update:modelValue', 'Podemos ligar agora?');
    campo.vm.$emit('blur');
    await flushPromises();
    expect(
      wrapper.find('[data-chave-gravar]').attributes('aria-disabled')
    ).toBeUndefined();
    await wrapper.find('[data-chave-gravar]').trigger('click');
    soltarPermissao({});
    await flushPromises();

    const atualizacoes = dispatch.mock.calls.filter(
      ([acao]) => acao === 'inboxes/updateInbox'
    );
    expect(atualizacoes).toHaveLength(1);
    expect(
      atualizacoes[0][1].channel.provider_config.call_permission_request_body
    ).toBe('Podemos ligar agora?');
    expect(InboxesAPI.setCallRecording).toHaveBeenCalledWith(
      5,
      expect.objectContaining({ recordingEnabled: true })
    );
    expect(wrapper.find('[data-meta-situacao]').text()).not.toContain(
      'NAO_SALVOU'
    );
    dispatch.mockImplementation(() => Promise.resolve());
  });

  // #3791: a parte Ligações fica fora do fieldset da página; quem só vê o canal não muda nada, nem pelo teclado.
  it.each([
    ['ligadas', { calling_enabled: true }, {}],
    ['pausadas', { calling_enabled: true }, { inbound_calls_enabled: false }],
    ['desligadas', {}, {}],
  ])(
    'quem só vê (%s): nenhuma chave, botão ou campo muda',
    async (_, config, inbox) => {
      const wrapper = mount(LigacoesDaMeta, {
        props: { inbox: { id: 5, ...inbox, provider_config: config } },
        global: {
          provide: { canalSoPodeVer: true },
          stubs: { PedirAjudaAEquipe: true },
        },
      });
      await flushPromises();
      expect(wrapper.find('[data-voltar-a-tocar]').exists()).toBe(false);
      expect(wrapper.find('[data-botao-ajustar]').exists()).toBe(false);
      wrapper.findAll('[role="switch"]').forEach(chave => {
        expect(chave.attributes('aria-disabled')).toBe('true');
      });
      wrapper.findAll('textarea').forEach(campo => {
        expect(campo.attributes('disabled')).toBeDefined();
      });
      await Promise.all(
        wrapper.findAll('[role="switch"]').map(chave => chave.trigger('click'))
      );
      await flushPromises();
      expect(InboxesAPI.enableWhatsappCalling).not.toHaveBeenCalled();
      expect(InboxesAPI.setInboundCalls).not.toHaveBeenCalled();
      expect(InboxesAPI.setCallRecording).not.toHaveBeenCalled();
      expect(wrapper.find('[data-meta-confirmar-desligar]').exists()).toBe(
        false
      );
    }
  );

  it('quem só vê as ligações pausadas: a chave diz "Pausado" e a frase diz a quem pedir', async () => {
    const wrapper = mount(LigacoesDaMeta, {
      props: {
        inbox: {
          id: 5,
          inbound_calls_enabled: false,
          provider_config: { calling_enabled: true },
        },
      },
      global: {
        provide: {
          canalSoPodeVer: true,
          canalQuemMuda: 'Bruno Lima',
          canalPedidoAoAdmin: {
            nome: 'Bruno',
            endereco: 'mailto:b@exemplo.com',
          },
        },
        stubs: { PedirAjudaAEquipe: true },
      },
    });
    await flushPromises();
    expect(
      wrapper.find('[data-chave-meta] [data-estado-da-chave]').text()
    ).toBe('CANAL_LIGACOES.PAUSADO');
    expect(wrapper.find('[data-peca-a-quem-muda]').text()).toBe(
      'CANAL_24H.SO_VER.VOLTAR_A_TOCAR'
    );
    expect(wrapper.find('[data-peca-escrever]').exists()).toBe(true);
  });

  it('quem só vê as ligações desligadas: sem "Ao ligar a chave", com a quem pedir', async () => {
    const wrapper = mount(LigacoesDaMeta, {
      props: { inbox: { id: 5, provider_config: {} } },
      global: {
        provide: { canalSoPodeVer: true, canalQuemMuda: 'Bruno Lima' },
        stubs: { PedirAjudaAEquipe: true },
      },
    });
    await flushPromises();
    expect(wrapper.find('[data-meta-info]').exists()).toBe(true);
    expect(wrapper.find('[data-frente-apoio]').exists()).toBe(false);
    expect(wrapper.find('[data-peca-a-quem-muda]').text()).toBe(
      'CANAL_24H.SO_VER.LIBERAR_LIGACOES'
    );
  });
});

// #3761: a resposta da Meta guardada no servidor (`calling_request`) aparece em qualquer visita.
describe('LigacoesDaMeta: a resposta guardada (#3761)', () => {
  beforeEach(() => vi.clearAllMocks());
  afterEach(() => {
    vi.useRealTimers();
    InboxesAPI.show.mockImplementation(() => new Promise(() => {}));
    dispatch.mockImplementation(() => Promise.resolve());
  });
  const daqui = minutos => new Date(Date.now() + minutos * 60000).toISOString();
  const comPedido = (pedido, provide) =>
    mount(LigacoesDaMeta, {
      props: { inbox: { id: 5, provider_config: {}, calling_request: pedido } },
      global: {
        provide,
        stubs: { PedirAjudaAEquipe: true, TextArea: true },
      },
    });

  it('recusa definitiva: a frase da Meta, o lugar, "Pedir de novo" e a ajuda', () => {
    const wrapper = comPedido({
      status: 'refused',
      reason: 'Este número ainda não pode receber ligações.',
      at: '2026-12-13T14:05:00Z',
    });
    const recusa = wrapper.find('[data-meta-recusou]');
    expect(recusa.exists()).toBe(true);
    expect(recusa.find('[data-meta-recusou-motivo]').text()).toContain(
      'Este número ainda não pode receber ligações.'
    );
    // a nossa frase simples fica; a da Meta vem abaixo, menor (DA)
    expect(recusa.text()).toContain('RECUSOU_SEM_MOTIVO');
    expect(recusa.find('[data-meta-recusou-onde]').exists()).toBe(true);
    expect(wrapper.find('[data-pedir-de-novo]').exists()).toBe(true);
    expect(wrapper.findComponent({ name: 'PedirAjudaAEquipe' }).exists()).toBe(
      true
    );
    expect(wrapper.find('[data-frente-apoio]').exists()).toBe(false);
  });

  it('recusa sem motivo: a frase genérica de sempre', () => {
    const wrapper = comPedido({
      status: 'refused',
      at: '2026-12-13T14:05:00Z',
    });
    expect(wrapper.find('[data-meta-recusou]').text()).toContain(
      'RECUSOU_SEM_MOTIVO'
    );
    expect(wrapper.find('[data-meta-recusou-motivo]').exists()).toBe(false);
  });

  it('passageira: diz que pede de novo sozinho, sem "Pedir de novo"', () => {
    const recusa = comPedido({
      status: 'refused',
      code: 80007,
      at: daqui(-1),
      retry_at: daqui(4),
    });
    const aviso = recusa.find('[data-meta-esperando]');
    expect(aviso.text()).toContain('ESPERANDO_RECUSA_TITULO');
    expect(aviso.text()).toContain('ESPERANDO_TEXTO');
    expect(recusa.find('[data-pedir-de-novo]').exists()).toBe(false);
    expect(recusa.find('[data-meta-recusou]').exists()).toBe(false);
    // a chave trava e diz que aguarda: tocar nela pediria por cima da nova tentativa
    const chave = recusa.find('[data-chave-meta]');
    expect(chave.attributes('aria-disabled')).toBe('true');
    expect(chave.find('[data-estado-da-chave]').text()).toBe(
      'CANAL_LIGACOES.AGUARDANDO'
    );

    const semResposta = comPedido({
      status: 'no_answer',
      at: daqui(-1),
      retry_at: daqui(29),
    });
    expect(semResposta.find('[data-meta-esperando]').text()).toContain(
      'ESPERANDO_SEM_RESPOSTA_TITULO'
    );
    expect(semResposta.find('[data-pedir-de-novo]').exists()).toBe(false);
  });

  it('a hora marcada passou há pouco: diz que está pedindo agora, sem prometer uma hora que já foi', () => {
    const wrapper = comPedido({
      status: 'no_answer',
      at: daqui(-6),
      retry_at: daqui(-1),
    });
    const aviso = wrapper.find('[data-meta-esperando]');
    expect(aviso.text()).toContain('ESPERANDO_AGORA_TEXTO');
    expect(aviso.text()).not.toContain('CANAL_LIGACOES.ESPERANDO_TEXTO');
  });

  it('a nova tentativa que se perdeu (hora passada há mais de 10 min) volta a oferecer "Pedir de novo"', () => {
    const wrapper = comPedido({
      status: 'no_answer',
      at: daqui(-20),
      retry_at: daqui(-15),
    });
    expect(wrapper.find('[data-meta-esperando]').exists()).toBe(false);
    expect(wrapper.find('[data-meta-nao-pediu]').exists()).toBe(true);
    expect(wrapper.find('[data-pedir-de-novo]').exists()).toBe(true);
  });

  it('sem resposta e sem nova tentativa: diz que já pedimos, "Pedir de novo" e a ajuda', () => {
    const wrapper = comPedido({ status: 'no_answer', at: daqui(-200) });
    expect(wrapper.find('[data-meta-nao-pediu]').text()).toContain(
      'JA_PEDIMOS_TEXTO'
    );
    expect(wrapper.find('[data-pedir-de-novo]').exists()).toBe(true);
  });

  it('falha do nosso lado: diz que o pedido não saiu daqui, com "Pedir de novo" e a ajuda', () => {
    const wrapper = comPedido({ status: 'failed', at: daqui(-1) });
    const aviso = wrapper.find('[data-meta-falhou]');
    expect(aviso.text()).toContain('FALHOU_TITULO');
    expect(aviso.text()).toContain('FALHOU_TEXTO');
    expect(wrapper.find('[data-pedir-de-novo]').exists()).toBe(true);
    // a falha é nossa: a ajuda é a ação principal
    const ajuda = wrapper.findComponent({ name: 'PedirAjudaAEquipe' });
    expect(ajuda.props('motivo')).toBe('FALHOU');
    expect(ajuda.props('principal')).toBe(true);
  });

  it('quem só vê a recusa: o motivo e a quem pedir, sem "Pedir de novo"', () => {
    const wrapper = comPedido(
      {
        status: 'refused',
        reason: 'Este número ainda não pode receber ligações.',
        at: daqui(-60),
      },
      { canalSoPodeVer: true, canalQuemMuda: 'Bruno Lima' }
    );
    expect(wrapper.find('[data-meta-recusou-motivo]').exists()).toBe(true);
    expect(wrapper.find('[data-meta-recusou-o-que-fazer]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-meta-recusou-onde]').exists()).toBe(false);
    expect(wrapper.find('[data-pedir-de-novo]').exists()).toBe(false);
    expect(wrapper.find('[data-peca-a-quem-muda]').text()).toBe(
      'CANAL_24H.SO_VER.LIBERAR_LIGACOES'
    );
  });

  it('liberadas ou sem pedido: nenhum aviso de resposta', () => {
    const ligadas = mount(LigacoesDaMeta, {
      props: {
        inbox: {
          id: 5,
          provider_config: { calling_enabled: true },
          calling_request: { status: 'enabled', at: daqui(-1) },
        },
      },
      global: { stubs: { PedirAjudaAEquipe: true, TextArea: true } },
    });
    expect(ligadas.find('[data-meta-recusou]').exists()).toBe(false);
    const vazio = comPedido({});
    expect(vazio.find('[data-frente-apoio]').exists()).toBe(true);
  });

  it('pedir de novo tira a resposta antiga da tela enquanto pede', async () => {
    InboxesAPI.enableWhatsappCalling.mockReturnValue(new Promise(() => {}));
    const wrapper = comPedido({ status: 'refused', at: daqui(-60) });
    await wrapper.find('[data-pedir-de-novo]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-meta-recusou]').exists()).toBe(false);
    expect(wrapper.find('[data-meta-pedindo]').exists()).toBe(true);
  });

  it('a recusa nesta visita traz a resposta guardada ao reler a caixa', async () => {
    InboxesAPI.enableWhatsappCalling.mockRejectedValue({
      response: { status: 422 },
    });
    let wrapper;
    dispatch.mockImplementation(acao => {
      if (acao === 'inboxes/getItem')
        return wrapper.setProps({
          inbox: {
            id: 5,
            provider_config: {},
            calling_request: {
              status: 'refused',
              code: 80007,
              at: daqui(0),
              retry_at: daqui(5),
            },
          },
        });
      return Promise.resolve();
    });
    wrapper = comPedido({});
    await wrapper.find('[data-chave-meta]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-meta-esperando]').exists()).toBe(true);
    expect(wrapper.find('[data-pedir-de-novo]').exists()).toBe(false);
  });

  it('o 422 desta visita com a falha nossa guardada: vale a guardada, não a recusa da Meta', async () => {
    InboxesAPI.enableWhatsappCalling.mockRejectedValue({
      response: { status: 422 },
    });
    let wrapper;
    dispatch.mockImplementation(acao =>
      acao === 'inboxes/getItem'
        ? wrapper.setProps({
            inbox: {
              id: 5,
              provider_config: {},
              calling_request: { status: 'failed', at: daqui(0) },
            },
          })
        : Promise.resolve()
    );
    wrapper = comPedido({});
    await wrapper.find('[data-chave-meta]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-meta-falhou]').exists()).toBe(true);
    expect(wrapper.find('[data-meta-recusou]').exists()).toBe(false);
  });

  it('a recusa desta visita some quando as ligações ligam', async () => {
    InboxesAPI.enableWhatsappCalling.mockRejectedValue({
      response: { status: 422 },
    });
    const wrapper = comPedido({});
    await wrapper.find('[data-chave-meta]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-meta-recusou]').exists()).toBe(true);
    await wrapper.setProps({
      inbox: { id: 5, provider_config: { calling_enabled: true } },
    });
    await wrapper.setProps({ inbox: { id: 5, provider_config: {} } });
    expect(wrapper.find('[data-meta-recusou]').exists()).toBe(false);
  });

  it('a nova tentativa do servidor liberou: relê a caixa para a chave ligar sem F5', async () => {
    vi.useFakeTimers();
    InboxesAPI.show.mockResolvedValue({
      data: { calling_request: { status: 'no_answer', retry_at: daqui(5) } },
    });
    const wrapper = comPedido({});
    await flushPromises();
    expect(wrapper.find('[data-meta-esperando]').exists()).toBe(true);
    expect(dispatch).not.toHaveBeenCalledWith('inboxes/getItem', 5);

    InboxesAPI.show.mockResolvedValue({
      data: { calling_request: { status: 'enabled', at: daqui(0) } },
    });
    vi.advanceTimersByTime(60000);
    await flushPromises();
    expect(wrapper.find('[data-meta-esperando]').exists()).toBe(false);
    expect(dispatch).toHaveBeenCalledWith('inboxes/getItem', 5);
    // Sem o provider_config (quem não é administrador), a chave não liga: não relê de novo a cada minuto.
    dispatch.mockClear();
    vi.advanceTimersByTime(60000);
    await flushPromises();
    expect(dispatch).not.toHaveBeenCalledWith('inboxes/getItem', 5);
    wrapper.unmount();
  });
});
